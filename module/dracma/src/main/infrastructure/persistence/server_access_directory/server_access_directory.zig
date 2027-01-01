//! The methods of `ServerAccessDirectory`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("application/access.zig");
const directories = @import("application/access.zig").directory;
const concurrency = @import("commons/concurrency.zig");
const logger = @import("commons/logger.zig");
const persistence = @import("commons/persistence.zig");
const pg = persistence.postgresql;
const Named = @import("domain/preferences.zig").Named;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const rows = @import("infrastructure/persistence/access_rows.zig");
const keeping = @import("infrastructure/persistence/server_access_directory/keeping.zig");
const types = @import("infrastructure/persistence/server_access_directory/types.zig");
const ServerAccessDirectory = types.ServerAccessDirectory;
const hash_max = types.hash_max;
const reload_pause_setting = types.reload_pause_setting;
const sql = types.sql;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.persistence.server_access_directory";
/// The hash of no password, of the same cost: what is checked for a CPF with none, so that the time of the answer does
/// not tell which ones are registered.
pub const no_hash = "$argon2id$v=19$m=19456,t=2,p=1$ztmjyQHrUspBeqHvGgtN9RXryurSslGsMaP9cFi9Trc$" ++
    "22VfWV/vZAXmyZlxLdrBpGq+nM1PYbnyPN4Ia537Pss";

/// Valid while `self` is.
pub fn directory(self: *ServerAccessDirectory) directories.AccessDirectory {
    return .{
        .context = self,
        .sign_in_fn = signIn,
        .sign_out_fn = signOut,
        .create_user_fn = createUser,
        .ledgers_fn = ledgers,
        .invitations_fn = invitations,
        .create_ledger_fn = createLedger,
        .answer_fn = answer,
        .members_fn = members,
        .pending_fn = pending,
        .invite_fn = invite,
        .revoke_fn = revoke,
        .remove_member_fn = removeMember,
        .rename_fn = rename,
        .remove_ledger_fn = removeLedger,
        .import_legacy_fn = importLegacy,
        .settings = .{ .context = self, .load_fn = settings, .keep_fn = keepSettings },
        .keep_code_fn = keepCode,
        .keep_reload_pause_fn = keepReloadPause,
    };
}

// Everything below needs a live server: it is tested in `test/database.zig`.

fn of(context: *anyopaque) *ServerAccessDirectory {
    return @ptrCast(@alignCast(context));
}

// coverage: off
pub fn user(self: *const ServerAccessDirectory, out: *[36]u8) ![]const u8 {
    return ids.text(self.me orelse return error.NotSignedIn, out);
}

// coverage: off
fn signIn(context: *anyopaque, credentials: directories.Credentials) anyerror!?access.User {
    const self = of(context);
    var hash: [hash_max]u8 = undefined;
    const kept = try self.stored(credentials.login, &hash);
    const known = if (kept) |one| one.hash else null;
    var made: ?[]const u8 = null;
    {
        const pass = try self.enter();
        defer self.leave(pass);
        const right = try keeping.matches(self.gpa, self.io, known orelse no_hash, credentials.password);
        if (known == null) {
            if (kept == null or !try self.asRole(credentials)) return null;
            made = try keeping.hashOf(self.gpa, self.io, credentials.password, &hash);
        } else if (!right) return null;
    }
    const found = kept orelse return null;
    if (made) |new| self.keepHash(credentials.login, new);
    self.me = found.user;
    self.login_len = @min(credentials.login.len, self.login.len);
    @memcpy(self.login[0..self.login_len], credentials.login[0..self.login_len]);
    return .{ .login = self.login[0..self.login_len], .name = self.name[0..self.name_len] };
}

/// Whether the password is the one of the role of the user, as the standalone mode asks it: a connection of its own,
/// out of the pool, closed at once. The server has to have checked the password: where it trusts who connects, any
/// would open. The initial administrator is no CPF, so it never gets here past the first line.
// coverage: off
pub fn asRole(self: *ServerAccessDirectory, credentials: directories.Credentials) !bool {
    if (!access.validLogin(credentials.login)) return false;
    var options = self.roles orelse return false;
    options.user = credentials.login;
    options.password = credentials.password;
    const opened = pg.PgConnection.open(self.gpa, self.io, options) catch |err| switch (err) {
        error.AuthenticationFailed => return false,
        else => return err,
    };
    defer opened.close();
    if (!opened.password_checked) logger.warn(module_name, "sign in by role refused: the database asks no password", .{});
    return opened.password_checked;
}

/// Keeps the hash of who signed in as its role. What fails does not stop the sign in: the next one tries again.
// coverage: off
pub fn keepHash(self: *ServerAccessDirectory, login: []const u8, hash: []const u8) void {
    call(self, sql.keep_hash, &.{ login, hash }) catch |err| {
        logger.warn(module_name, "password hash not kept: {t}", .{err});
        return self.link.release();
    };
    logger.trace(module_name, "password hash kept for a user of the standalone mode", .{});
}

// coverage: off
pub fn enter(self: *ServerAccessDirectory) !?concurrency.Gate.Pass {
    const gate = self.gate orelse return null;
    return try gate.enter();
}

// coverage: off
pub fn leave(self: *ServerAccessDirectory, pass: ?concurrency.Gate.Pass) void {
    const gate = self.gate orelse return;
    if (pass) |taken| gate.leave(taken);
}

/// The id, the name (into `self.name`) and the hash (into `out`) of `login`, read with the connection given back
/// right after; null for a login that is no user.
// coverage: off
pub fn stored(self: *ServerAccessDirectory, login: []const u8, out: *[hash_max]u8) !?ServerAccessDirectory.Stored {
    defer self.link.release();
    const conn = try self.link.acquire();
    var answered = conn.query(sql.find_user, &.{login}) catch |err| return keeping.settled(conn, err);
    defer answered.finish();
    const row = (answered.next() catch |err| return keeping.settled(conn, err)) orelse return null;
    const name = row.text(1);
    self.name_len = @min(name.len, self.name.len);
    @memcpy(self.name[0..self.name_len], name[0..self.name_len]);
    const user_id = try rows.id(row.text(0));
    const hash = row.get(2) orelse return .{ .user = user_id, .hash = null };
    if (hash.len > out.len) return null;
    @memcpy(out[0..hash.len], hash);
    return .{ .user = user_id, .hash = out[0..hash.len] };
}

fn signOut(_: *anyopaque) void {}

// coverage: off
fn createUser(context: *anyopaque, spec: directories.NewUser) anyerror!void {
    const self = of(context);
    var out: [hash_max]u8 = undefined;

    const hash = hashed: {
        const pass = try self.enter();
        defer self.leave(pass);
        break :hashed try keeping.hashOf(self.gpa, self.io, spec.password, &out);
    };
    // In the transaction of the user: a user that is not made leaves the code good.
    var used: [36]u8 = undefined;
    if (try self.single(sql.use_code, &.{ spec.login, spec.code }, &used) == null) return error.BadCode;
    try self.call(sql.create_user, &.{ spec.login, spec.name, hash });
}

// coverage: off
fn keepCode(context: *anyopaque, code: directories.Code) anyerror!void {
    var seconds: [20]u8 = undefined;
    const lasts = try std.fmt.bufPrint(&seconds, "{d}", .{code.lasts_ms / std.time.ms_per_s});
    try of(context).call(sql.keep_code, &.{ code.login, code.hash, lasts });
}

// coverage: off
fn keepReloadPause(context: *anyopaque, seconds: u32) anyerror!void {
    var out: [10]u8 = undefined;
    try of(context).call(sql.keep_setting, &.{ reload_pause_setting, try std.fmt.bufPrint(&out, "{d}", .{seconds}) });
}

// coverage: off
fn ledgers(context: *anyopaque, scratch: Allocator) anyerror![]const access.Ledger {
    const self = of(context);
    var me: [36]u8 = undefined;
    return self.list(scratch, access.Ledger, 4, rows.ledger, sql.ledgers, &.{try self.user(&me)});
}

// coverage: off
fn invitations(context: *anyopaque, scratch: Allocator) anyerror![]const access.Invitation {
    const self = of(context);
    var me: [36]u8 = undefined;
    return self.list(scratch, access.Invitation, 4, rows.invitation, sql.invitations, &.{try self.user(&me)});
}

// coverage: off
fn members(context: *anyopaque, scratch: Allocator, ledger: Id) anyerror![]const access.Member {
    const self = of(context);
    var me: [36]u8 = undefined;
    var in: [36]u8 = undefined;
    return self.list(scratch, access.Member, 5, rows.member, sql.members, &.{ ids.text(ledger, &in), try self.user(&me) });
}

// coverage: off
fn pending(context: *anyopaque, scratch: Allocator, ledger: Id) anyerror![]const access.Pending {
    const self = of(context);
    var me: [36]u8 = undefined;
    var in: [36]u8 = undefined;
    return self.list(scratch, access.Pending, 4, rows.invited, sql.pending, &.{ ids.text(ledger, &in), try self.user(&me) });
}

/// A ledger owned by the user, with the five roots of its chart.
// coverage: off
fn createLedger(context: *anyopaque, name: []const u8) anyerror!Id {
    const self = of(context);
    var me: [36]u8 = undefined;
    var out: [36]u8 = undefined;
    const made = try self.single(sql.create_ledger, &.{name}, &out) orelse return error.BadRow;
    try self.call(sql.add_owner, &.{ made, try self.user(&me) });
    try self.call(sql.add_roots, &.{made});
    return rows.id(made);
}

// coverage: off
fn answer(context: *anyopaque, invitation: Id, accept: bool) anyerror!void {
    const self = of(context);
    var me: [36]u8 = undefined;
    var text: [36]u8 = undefined;
    const choice: []const u8 = if (accept) "true" else "false";
    var out: [36]u8 = undefined;
    const ledger = try self.single(sql.answer, &.{ ids.text(invitation, &text), try self.user(&me), choice }, &out) orelse
        return error.NotFound;
    if (accept) try self.call(sql.join, &.{ ids.text(invitation, &text), ledger });
}

// coverage: off
fn invite(context: *anyopaque, spec: directories.Invite) anyerror!void {
    const self = of(context);
    var me: [36]u8 = undefined;
    var in: [36]u8 = undefined;
    var guest: [36]u8 = undefined;
    const found = try self.single(sql.find_guest, &.{spec.login}, &guest) orelse return error.NotFound;
    var out: [36]u8 = undefined;
    const params = [_]persistence.Param{ ids.text(spec.ledger, &in), found, try self.user(&me), spec.role.code() };
    if (try self.single(sql.is_member, params[0..2], &out) != null) return error.AlreadyExists;
    _ = try self.single(sql.invite, &params, &out) orelse return error.Denied;
}

// coverage: off
fn revoke(context: *anyopaque, invitation: Id) anyerror!void {
    const self = of(context);
    var me: [36]u8 = undefined;
    var in: [36]u8 = undefined;
    var text: [36]u8 = undefined;
    var out: [36]u8 = undefined;
    const ledger = ids.text(self.ledger orelse return error.NotFound, &in);
    _ = try self.single(sql.revoke, &.{ ids.text(invitation, &text), ledger, try self.user(&me) }, &out) orelse return error.NotFound;
}

// coverage: off
fn removeMember(context: *anyopaque, ledger: Id, member: Id) anyerror!void {
    const self = of(context);
    var me: [36]u8 = undefined;
    var in: [36]u8 = undefined;
    var who: [36]u8 = undefined;
    var out: [36]u8 = undefined;
    const params = [_]persistence.Param{ ids.text(ledger, &in), ids.text(member, &who), try self.user(&me) };
    _ = try self.single(sql.remove_member, &params, &out) orelse return error.NotFound;
}

// coverage: off
fn rename(context: *anyopaque, ledger: Id, name: []const u8) anyerror!void {
    const self = of(context);
    var me: [36]u8 = undefined;
    var in: [36]u8 = undefined;
    var out: [36]u8 = undefined;
    _ = try self.single(sql.rename, &.{ ids.text(ledger, &in), name, try self.user(&me) }, &out) orelse return error.NotFound;
}

// coverage: off
fn removeLedger(context: *anyopaque, ledger: Id) anyerror!void {
    const self = of(context);
    var me: [36]u8 = undefined;
    var in: [36]u8 = undefined;
    var out: [36]u8 = undefined;
    const params = [_]persistence.Param{ ids.text(ledger, &in), try self.user(&me) };
    _ = try self.single(sql.owned, &params, &out) orelse return error.Denied;
    try self.call(sql.remove_legs, params[0..1]);
    try self.call(sql.remove_ledger, params[0..1]);
}

/// The data of the Java dracma belong to the standalone mode: the server never brings them.
fn importLegacy(_: *anyopaque, _: []const u8) anyerror!bool {
    return false;
}

// coverage: off
fn settings(context: *anyopaque, scratch: Allocator) anyerror![]const Named {
    const self = of(context);
    var me: [36]u8 = undefined;
    return self.list(scratch, Named, 2, rows.setting, sql.settings, &.{try self.user(&me)});
}

// coverage: off
fn keepSettings(context: *anyopaque, given: []const Named) anyerror!void {
    const self = of(context);
    var me: [36]u8 = undefined;
    const user_id = try self.user(&me);
    for (given) |one| try self.call(sql.keep_preference, &.{ user_id, one.name, one.value });
}

/// Runs `text`, dropping what it answers.
// coverage: off
pub fn call(self: *ServerAccessDirectory, text: []const u8, params: []const persistence.Param) !void {
    const conn = try self.link.acquire();
    conn.exec(text, params) catch |err| return keeping.settled(conn, err);
}

/// The first column of the first row, copied to `out`; null when there is no row.
// coverage: off
pub fn single(self: *ServerAccessDirectory, text: []const u8, params: []const persistence.Param, out: *[36]u8) !?[]const u8 {
    const conn = try self.link.acquire();
    var answered = conn.query(text, params) catch |err| return keeping.settled(conn, err);
    defer answered.finish();
    const row = (answered.next() catch |err| return keeping.settled(conn, err)) orelse return null;
    const value = row.text(0);
    const size = @min(value.len, out.len);
    @memcpy(out[0..size], value[0..size]);
    // What was written may still be refused after its row.
    answered.end() catch |err| return keeping.settled(conn, err);
    return out[0..size];
}

/// Every row of `text`, its first `width` cells mapped to a `T`.
// coverage: off
// parameters: 7
pub fn list(
    self: *ServerAccessDirectory,
    scratch: Allocator,
    comptime T: type,
    comptime width: usize,
    comptime map: fn (Allocator, [width][]const u8) rows.Error!T,
    text: []const u8,
    params: []const persistence.Param,
) ![]const T {
    var found: std.ArrayList(T) = .empty;
    const conn = try self.link.acquire();
    var answered = conn.query(text, params) catch |err| return keeping.settled(conn, err);
    defer answered.finish();
    while (answered.next() catch |err| return keeping.settled(conn, err)) |row| {
        var cells: [width][]const u8 = undefined;
        for (&cells, 0..) |*cell, at| cell.* = row.text(at);
        try found.append(scratch, try map(scratch, cells));
    }
    return found.items;
}
