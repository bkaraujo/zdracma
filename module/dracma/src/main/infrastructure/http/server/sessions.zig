//! The sessions of the users of the server. Entrar opens one: the server answers a random token (256 bits, in hex) that
//! the client sends in `Authorization: Bearer` from then on, and keeps only its SHA-256, so the memory of the server does
//! not hold what opens a session. A session not used for `idle_timeout_ms` ends (`find` and `sweep`); Sair ends it.
//! Wrong passwords for a login, `max_failures` in a row, make that login wait, the wait doubling at each one more, up
//! to 15 minutes; they are forgotten 15 minutes after the wait ends, or at the right password. A password counts as wrong
//! from before it is checked (`attempt`), so many sent at once do not go past the wait; the right one takes it all back
//! (`succeeded`), and one that could not be checked, itself (`forgive`). At most `max_tracked` logins are kept. All under one lock,
//! held only to read or change the tables, never while waiting.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("application/access.zig");
const logger = @import("commons/logger.zig");
const config = @import("config.zig");
const Id = @import("domain/shared.zig").id.Id;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.http.server";

/// The token in hex: 32 random bytes.
pub const token_len = 64;
/// The longest wait of a login after wrong passwords.
pub const max_wait_ms: i64 = 15 * std.time.ms_per_min;

/// The limits of the sessions; the pause between reloads may change while the server runs (`setReloadPause`).
pub const Settings = struct {
    idle_timeout_ms: u64 = 1_800_000,
    max_failures: u32 = 5,
    /// Logins whose wrong passwords are kept at once: past them the one with the fewest gives its place.
    max_tracked: u32 = 10_000,
    /// Seconds between two reloads (F5) of a session.
    reload_pause_s: u32 = config.default_reload_pause_s,
};

/// Who a session is of, copied out of the table.
pub const Session = struct {
    user: Id,
    login_bytes: [access.login_max]u8 = undefined,
    login_len: usize = 0,
    name_bytes: [4 * access.name_max]u8 = undefined,
    name_len: usize = 0,
    seen_ms: i64 = 0,
    /// May enter the administrator mode (`dracma.admin.cpfs`).
    admin: bool = false,
    /// When the administrator mode ends; 0 while it was never entered.
    sudo_until_ms: i64 = 0,
    /// When it last reloaded (F5); null before the first.
    reloaded_ms: ?i64 = null,

    pub fn of(user: Id, signed: access.User, now_ms: i64) Session {
        var made: Session = .{ .user = user, .seen_ms = now_ms, .admin = signed.admin };
        made.login_len = @min(signed.login.len, made.login_bytes.len);
        @memcpy(made.login_bytes[0..made.login_len], signed.login[0..made.login_len]);
        made.name_len = @min(signed.name.len, made.name_bytes.len);
        @memcpy(made.name_bytes[0..made.name_len], signed.name[0..made.name_len]);
        return made;
    }

    pub fn login(self: *const Session) []const u8 {
        return self.login_bytes[0..self.login_len];
    }

    pub fn name(self: *const Session) []const u8 {
        return self.name_bytes[0..self.name_len];
    }
};

/// The wrong passwords of a login: how many, until when it waits, and when they are forgotten.
const Failure = struct { count: u32, until_ms: i64, forget_ms: i64 };

/// The SHA-256 of a token: what a session is found by, as the token itself is not kept.
const Key = [std.crypto.hash.sha2.Sha256.digest_length]u8;

/// The open sessions and the wrong passwords, in memory only: they end with the server. Safe from any thread.
pub const Sessions = struct {
    gpa: Allocator,
    io: std.Io,
    settings: Settings,
    mutex: std.Io.Mutex = .init,
    open_sessions: std.AutoHashMapUnmanaged(Key, Session) = .empty,
    /// By login; the keys belong to the table.
    failures: std.StringHashMapUnmanaged(Failure) = .empty,

    pub fn init(gpa: Allocator, io: std.Io, settings: Settings) Sessions {
        logger.debug(module_name, "sessions initializing", .{});
        return .{ .gpa = gpa, .io = io, .settings = settings };
    }

    pub fn deinit(self: *Sessions) void {
        logger.debug(module_name, "sessions closing ({d} open)", .{self.open_sessions.count()});
        self.open_sessions.deinit(self.gpa);
        var keys = self.failures.keyIterator();
        while (keys.next()) |key| self.gpa.free(key.*);
        self.failures.deinit(self.gpa);
    }

    /// A new session of `session`: its token, in hex.
    pub fn open(self: *Sessions, session: Session) Allocator.Error![token_len]u8 {
        var secret: [token_len / 2]u8 = undefined;
        self.io.random(&secret);
        const token = std.fmt.bytesToHex(secret, .lower);
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        try self.open_sessions.put(self.gpa, keyOf(&token), session);
        logger.debug(module_name, "session opened", .{});
        return token;
    }

    /// The session of `token`, marked as used now; null when there is none, or it was idle too long (then it ends).
    pub fn find(self: *Sessions, token: []const u8, now_ms: i64) ?Session {
        const key = keyOf(token);
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        const found = self.open_sessions.getPtr(key) orelse return null;
        if (self.expired(found.*, now_ms)) {
            _ = self.open_sessions.remove(key);
            return null;
        }
        found.seen_ms = now_ms;
        return found.*;
    }

    /// Ends the session of `token`, if any.
    pub fn close(self: *Sessions, token: []const u8) void {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        if (self.open_sessions.remove(keyOf(token))) logger.debug(module_name, "session closed", .{});
    }

    /// Ends the sessions idle too long, and forgets the wrong passwords of long ago; how many sessions ended.
    pub fn sweep(self: *Sessions, now_ms: i64) usize {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        var ended: usize = 0;
        var sessions = self.open_sessions.iterator();
        while (sessions.next()) |entry| {
            if (!self.expired(entry.value_ptr.*, now_ms)) continue;
            self.open_sessions.removeByPtr(entry.key_ptr);
            ended += 1;
        }
        var waits = self.failures.iterator();
        while (waits.next()) |entry| {
            if (entry.value_ptr.forget_ms > now_ms) continue;
            const key = entry.key_ptr.*;
            self.failures.removeByPtr(entry.key_ptr);
            self.gpa.free(key);
        }
        return ended;
    }

    /// For a `Periodic`: `sweep` now.
    pub fn lookAfter(context: *anyopaque) void {
        const self: *Sessions = @ptrCast(@alignCast(context));
        const ended = self.sweep(nowMs(self.io));
        if (ended > 0) logger.debug(module_name, "sessions closed idle ({d})", .{ended});
    }

    /// Enters the administrator mode in the session of `token`, until `until_ms`; false when there is no such session.
    pub fn elevate(self: *Sessions, token: []const u8, until_ms: i64) bool {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        const found = self.open_sessions.getPtr(keyOf(token)) orelse return false;
        found.sudo_until_ms = until_ms;
        return true;
    }

    /// Leaves the administrator mode in the session of `token`, if any.
    pub fn lower(self: *Sessions, token: []const u8) void {
        _ = self.elevate(token, 0);
    }

    /// How long the session of `token` still waits to reload (F5); 0 when it may, and then its pause starts over. One
    /// refused does not make it longer.
    pub fn reload(self: *Sessions, token: []const u8, now_ms: i64) i64 {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        const found = self.open_sessions.getPtr(keyOf(token)) orelse return 0;

        const reloads = @import("application/access.zig").reload;
        const left = reloads.left(found.reloaded_ms, now_ms, self.settings.reload_pause_s);
        if (left == 0) found.reloaded_ms = now_ms;
        return left;
    }

    /// The pause between two reloads of a session, in seconds.
    pub fn reloadPause(self: *Sessions) u32 {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        return self.settings.reload_pause_s;
    }

    /// Changes the pause, for every session, from now on.
    pub fn setReloadPause(self: *Sessions, seconds: u32) void {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        self.settings.reload_pause_s = seconds;
    }

    /// How the sessions are at `now_ms`, for the screen Administração.
    pub const Stats = struct { open: u32 = 0, waiting: u32 = 0, sudo: u32 = 0 };

    pub fn stats(self: *Sessions, now_ms: i64) Stats {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        var out: Stats = .{ .open = @intCast(self.open_sessions.count()) };
        var sessions = self.open_sessions.valueIterator();
        while (sessions.next()) |session| out.sudo += @intFromBool(session.sudo_until_ms > now_ms);
        var waits = self.failures.valueIterator();
        while (waits.next()) |failure| out.waiting += @intFromBool(failure.until_ms > now_ms);
        return out;
    }

    pub fn count(self: *Sessions) usize {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        return self.open_sessions.count();
    }

    /// Whether a password of `login` may be checked now; then it already counts as a wrong one.
    pub fn attempt(self: *Sessions, login: []const u8, now_ms: i64) Allocator.Error!bool {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        if (self.failures.get(login)) |failure| {
            if (failure.until_ms > now_ms) return false;
        } else if (self.failures.count() >= self.settings.max_tracked) self.giveUp();
        const entry = try self.failures.getOrPut(self.gpa, login);
        if (!entry.found_existing) {
            entry.key_ptr.* = self.gpa.dupe(u8, login) catch |err| {
                self.failures.removeByPtr(entry.key_ptr);
                return err;
            };
            entry.value_ptr.* = .{ .count = 0, .until_ms = 0, .forget_ms = 0 };
        }
        entry.value_ptr.count += 1;
        entry.value_ptr.until_ms = now_ms + waitAfter(entry.value_ptr.count, self.settings.max_failures);
        entry.value_ptr.forget_ms = entry.value_ptr.until_ms + max_wait_ms;
        return true;
    }

    /// Forgets the login with the fewest wrong passwords, the one forgotten soonest among those: not one under attack.
    /// With the lock.
    fn giveUp(self: *Sessions) void {
        var least: ?*const []const u8 = null;
        var lowest: Failure = .{ .count = std.math.maxInt(u32), .until_ms = 0, .forget_ms = std.math.maxInt(i64) };
        var kept = self.failures.iterator();
        while (kept.next()) |entry| {
            const failure = entry.value_ptr.*;
            if (failure.count > lowest.count) continue;
            if (failure.count == lowest.count and failure.forget_ms >= lowest.forget_ms) continue;
            lowest = failure;
            least = entry.key_ptr;
        }
        if (least) |key| self.drop(key.*);
    }

    /// Takes back the last `attempt` of `login`: its password could not be checked.
    pub fn forgive(self: *Sessions, login: []const u8) void {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        const failure = self.failures.getPtr(login) orelse return;
        failure.count -= 1;
        failure.until_ms = 0;
        if (failure.count == 0) self.drop(login);
    }

    /// The right password for `login`: its wrong ones are forgotten.
    pub fn succeeded(self: *Sessions, login: []const u8) void {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        self.drop(login);
    }

    fn drop(self: *Sessions, login: []const u8) void {
        const removed = self.failures.fetchRemove(login) orelse return;
        self.gpa.free(removed.key);
    }

    fn expired(self: *const Sessions, session: Session, now_ms: i64) bool {
        return now_ms - session.seen_ms >= @as(i64, @intCast(self.settings.idle_timeout_ms));
    }
};

/// The wait after `count` wrong passwords: none up to `max`, then 1 s doubling, up to `max_wait_ms`.
pub fn waitAfter(count: u32, max: u32) i64 {
    if (count < max) return 0;
    const doublings = @min(count - max, 20);
    return @min(@as(i64, std.time.ms_per_s) << @intCast(doublings), max_wait_ms);
}

fn keyOf(token: []const u8) Key {
    var key: Key = undefined;
    std.crypto.hash.sha2.Sha256.hash(token, &key, .{});
    return key;
}

/// Milliseconds of the monotonic clock.
pub fn nowMs(io: std.Io) i64 {
    return @intCast(@divTrunc(std.Io.Clock.awake.now(io).nanoseconds, std.time.ns_per_ms));
}
