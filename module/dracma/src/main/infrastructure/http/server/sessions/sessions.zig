//! The methods of `Sessions`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const logger = @import("commons/logger.zig");
const types = @import("infrastructure/http/server/sessions/types.zig");
const Failure = types.Failure;
const Session = types.Session;
const Sessions = types.Sessions;
const Settings = types.Settings;
const max_wait_ms = types.max_wait_ms;
const waitings = @import("infrastructure/http/server/sessions/waiting.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.http.server.sessions";

/// The token in hex: 32 random bytes.
pub const token_len = 64;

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
    try self.open_sessions.put(self.gpa, waitings.keyOf(&token), session);
    logger.debug(module_name, "session opened", .{});
    return token;
}

/// The session of `token`, marked as used now; null when there is none, or it was idle too long (then it ends).
pub fn find(self: *Sessions, token: []const u8, now_ms: i64) ?Session {
    const key = waitings.keyOf(token);
    self.mutex.lockUncancelable(self.io);
    defer self.mutex.unlock(self.io);
    const found = self.open_sessions.getPtr(key) orelse return null;
    if (expired(self, found.*, now_ms)) {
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
    if (self.open_sessions.remove(waitings.keyOf(token))) logger.debug(module_name, "session closed", .{});
}

/// Ends the sessions idle too long, and forgets the wrong passwords of long ago; how many sessions ended.
pub fn sweep(self: *Sessions, now_ms: i64) usize {
    self.mutex.lockUncancelable(self.io);
    defer self.mutex.unlock(self.io);
    var ended: usize = 0;
    var sessions = self.open_sessions.iterator();
    while (sessions.next()) |entry| {
        if (!expired(self, entry.value_ptr.*, now_ms)) continue;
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
    const ended = self.sweep(waitings.nowMs(self.io));
    if (ended > 0) logger.debug(module_name, "sessions closed idle ({d})", .{ended});
}

/// Enters the administrator mode in the session of `token`, until `until_ms`; false when there is no such session.
pub fn elevate(self: *Sessions, token: []const u8, until_ms: i64) bool {
    self.mutex.lockUncancelable(self.io);
    defer self.mutex.unlock(self.io);
    const found = self.open_sessions.getPtr(waitings.keyOf(token)) orelse return false;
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
    const found = self.open_sessions.getPtr(waitings.keyOf(token)) orelse return 0;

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

pub fn stats(self: *Sessions, now_ms: i64) Sessions.Stats {
    self.mutex.lockUncancelable(self.io);
    defer self.mutex.unlock(self.io);
    var out: Sessions.Stats = .{ .open = @intCast(self.open_sessions.count()) };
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
    } else if (self.failures.count() >= self.settings.max_tracked) giveUp(self);
    const entry = try self.failures.getOrPut(self.gpa, login);
    if (!entry.found_existing) {
        entry.key_ptr.* = self.gpa.dupe(u8, login) catch |err| {
            self.failures.removeByPtr(entry.key_ptr);
            return err;
        };
        entry.value_ptr.* = .{ .count = 0, .until_ms = 0, .forget_ms = 0 };
    }
    entry.value_ptr.count += 1;
    entry.value_ptr.until_ms = now_ms + waitings.waitAfter(entry.value_ptr.count, self.settings.max_failures);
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
    if (least) |key| drop(self, key.*);
}

/// Takes back the last `attempt` of `login`: its password could not be checked.
pub fn forgive(self: *Sessions, login: []const u8) void {
    self.mutex.lockUncancelable(self.io);
    defer self.mutex.unlock(self.io);
    const failure = self.failures.getPtr(login) orelse return;
    failure.count -= 1;
    failure.until_ms = 0;
    if (failure.count == 0) drop(self, login);
}

/// The right password for `login`: its wrong ones are forgotten.
pub fn succeeded(self: *Sessions, login: []const u8) void {
    self.mutex.lockUncancelable(self.io);
    defer self.mutex.unlock(self.io);
    drop(self, login);
}

fn drop(self: *Sessions, login: []const u8) void {
    const removed = self.failures.fetchRemove(login) orelse return;
    self.gpa.free(removed.key);
}

fn expired(self: *const Sessions, session: Session, now_ms: i64) bool {
    return now_ms - session.seen_ms >= @as(i64, @intCast(self.settings.idle_timeout_ms));
}
