//! Adapter of the port `AccessDirectory` over PostgreSQL: the session of the user is a connection that logs in with its
//! own role, so the policies of the database see who it is and show it only its ledgers. Creating a user is the one
//! thing done as the owner of the database, on a connection opened for it and closed after. The password is only passed
//! to the server (or to the SCRAM verifier); it is never kept or logged.
const std = @import("std");
const Allocator = std.mem.Allocator;

const directories = @import("application/ports/access_directory.zig");
const logger = @import("commons/logger.zig");
const persistence = @import("commons/persistence.zig");
const pg = persistence.postgresql;
const access = @import("domain/access/access.zig");
const Named = @import("domain/preferences/settings.zig").Named;
const ids = @import("domain/shared/id.zig");
const rows = @import("infrastructure/persistence/access_rows.zig");
const Holder = @import("infrastructure/persistence/schema/startup.zig").Holder;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.persistence";

/// The adapter: it owns the connection of the session, closed by `deinit`, and borrows the holder and the twin.
pub const PostgresAccessDirectory = struct {
    gpa: Allocator,
    io: std.Io,
    /// Host, port and database; the user and the password are of the owner, who creates users.
    options: pg.Options,
    /// The claim of the mode on the database: without it nothing is written (`error.Unclaimed`). None, it is not asked.
    holder: ?*Holder = null,
    /// The connection of the user of the session; null before signing in.
    session: ?*persistence.Connection = null,
    /// The directory that only reads: its session is opened and closed with this one, so that the lists and the opening
    /// of a ledger never wait for a change. It signs in and writes nothing itself.
    twin: ?*PostgresAccessDirectory = null,
    /// Held by whoever uses the session of this directory when it is a twin: it is closed from another thread.
    guard: std.Io.Mutex = .init,
    /// The login and the name of the user of the session.
    login: [access.login_max]u8 = undefined,
    login_len: usize = 0,
    name: [4 * access.name_max]u8 = undefined,
    name_len: usize = 0,

    /// Valid while `self` is.
    pub fn directory(self: *PostgresAccessDirectory) directories.AccessDirectory {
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
        };
    }

    /// Closes the session, if any.
    pub fn deinit(self: *PostgresAccessDirectory) void {
        signOut(self);
    }

    // Everything below needs a live server: the SQL and the rows are tested apart, the whole in `test/database.zig`.

    fn of(context: *anyopaque) *PostgresAccessDirectory {
        return @ptrCast(@alignCast(context));
    }

    // coverage: off
    pub fn connection(self: *PostgresAccessDirectory) !*persistence.Connection {
        const session = self.session orelse return error.NotSignedIn;
        // A connection that fell does not come back, and the password was not kept: Entrar again.
        return if (session.broken) error.Expired else session;
    }

    /// The connection of the session for a write, with the database still of this mode.
    // coverage: off
    fn writing(self: *PostgresAccessDirectory) !*persistence.Connection {
        const conn = try self.connection();
        try self.claimed();
        return conn;
    }

    // coverage: off
    fn claimed(self: *PostgresAccessDirectory) error{Unclaimed}!void {
        const holder = self.holder orelse return;
        if (!holder.confirm()) return error.Unclaimed;
    }

    // coverage: off
    fn signIn(context: *anyopaque, credentials: directories.Credentials) anyerror!?access.User {
        const self = of(context);
        signOut(self);
        var options = self.options;
        options.user = credentials.login;
        options.password = credentials.password;
        const opened = pg.PgConnection.open(self.gpa, self.io, options) catch |err| switch (err) {
            error.AuthenticationFailed => return null,
            else => return err,
        };
        var out: [4 * access.name_max]u8 = undefined;
        const name = named(opened, &out) catch |err| {
            opened.close();
            return err;
        } orelse {
            logger.debug(module_name, "the role is not a user of dracma", .{});
            opened.close();
            return null;
        };
        self.pair(options) catch |err| {
            opened.close();
            return err;
        };
        self.session = opened;
        self.login_len = @min(credentials.login.len, self.login.len);
        @memcpy(self.login[0..self.login_len], credentials.login[0..self.login_len]);
        self.name_len = name.len;
        @memcpy(self.name[0..name.len], name);
        return .{ .login = self.login[0..self.login_len], .name = self.name[0..self.name_len] };
    }

    /// Opens the session of the twin, with what signed in here.
    // coverage: off
    fn pair(self: *PostgresAccessDirectory, options: pg.Options) !void {
        const twin = self.twin orelse return;
        const opened = try pg.PgConnection.open(self.gpa, self.io, options);
        twin.guard.lockUncancelable(twin.io);
        defer twin.guard.unlock(twin.io);
        twin.session = opened;
    }

    /// Whether `password` is the one of the role of `login`: a connection opened with them and closed at once. The
    /// session stays as it was (the administrator mode asks the password again).
    // coverage: off
    pub fn verify(self: *PostgresAccessDirectory, login: []const u8, password: []const u8) !bool {
        var options = self.options;
        options.user = login;
        options.password = password;
        const opened = pg.PgConnection.open(self.gpa, self.io, options) catch |err| switch (err) {
            error.AuthenticationFailed => return false,
            else => return err,
        };
        opened.close();
        return true;
    }

    /// The login of the session; empty before signing in.
    // coverage: off
    pub fn signedLogin(self: *const PostgresAccessDirectory) []const u8 {
        return if (self.session == null) "" else self.login[0..self.login_len];
    }

    // coverage: off
    fn signOut(context: *anyopaque) void {
        const self = of(context);
        if (self.twin) |twin| {
            // Waits for the read on its way.
            twin.guard.lockUncancelable(twin.io);
            defer twin.guard.unlock(twin.io);
            signOut(twin);
        }
        if (self.session) |open| {
            open.close();
            self.session = null;
        }
    }

    // coverage: off
    fn createUser(context: *anyopaque, user: directories.NewUser) anyerror!void {
        const self = of(context);
        const provisioning = @import("infrastructure/persistence/schema/provisioning.zig");
        try self.claimed();
        const owner = try pg.PgConnection.open(self.gpa, self.io, self.options);
        defer owner.close();
        provisioning.createUser(self.gpa, self.io, owner, user) catch |err| return settled(owner, err);
    }

    // coverage: off
    fn ledgers(context: *anyopaque, scratch: Allocator) anyerror![]const access.Ledger {
        return list(of(context), scratch, Listing(access.Ledger, 4, rows.ledger, rows.ledgers), &.{});
    }

    // coverage: off
    fn invitations(context: *anyopaque, scratch: Allocator) anyerror![]const access.Invitation {
        return list(of(context), scratch, Listing(access.Invitation, 4, rows.invitation, rows.invitations), &.{});
    }

    // coverage: off
    fn members(context: *anyopaque, scratch: Allocator, ledger: ids.Id) anyerror![]const access.Member {
        var text: [36]u8 = undefined;
        return list(of(context), scratch, Listing(access.Member, 5, rows.member, rows.members), &.{ids.text(ledger, &text)});
    }

    // coverage: off
    fn pending(context: *anyopaque, scratch: Allocator, ledger: ids.Id) anyerror![]const access.Pending {
        var text: [36]u8 = undefined;
        return list(of(context), scratch, Listing(access.Pending, 4, rows.invited, rows.pending), &.{ids.text(ledger, &text)});
    }

    // coverage: off
    fn createLedger(context: *anyopaque, name: []const u8) anyerror!ids.Id {
        const self = of(context);
        var out: [36]u8 = undefined;
        const made = try single(self, rows.create_ledger, &.{name}, &out) orelse return error.BadRow;
        return rows.id(made);
    }

    // coverage: off
    fn answer(context: *anyopaque, invitation: ids.Id, accept: bool) anyerror!void {
        var text: [36]u8 = undefined;
        const choice: []const u8 = if (accept) "true" else "false";
        try call(of(context), rows.answer, &.{ ids.text(invitation, &text), choice });
    }

    // coverage: off
    fn invite(context: *anyopaque, spec: directories.Invite) anyerror!void {
        var text: [36]u8 = undefined;
        try call(of(context), rows.invite, &.{ ids.text(spec.ledger, &text), spec.login, spec.role.code() });
    }

    // coverage: off
    fn revoke(context: *anyopaque, invitation: ids.Id) anyerror!void {
        var text: [36]u8 = undefined;
        try call(of(context), rows.revoke, &.{ids.text(invitation, &text)});
    }

    // coverage: off
    fn removeMember(context: *anyopaque, ledger: ids.Id, user: ids.Id) anyerror!void {
        var ledger_text: [36]u8 = undefined;
        var user_text: [36]u8 = undefined;
        try call(of(context), rows.remove_member, &.{ ids.text(ledger, &ledger_text), ids.text(user, &user_text) });
    }

    // coverage: off
    fn rename(context: *anyopaque, ledger: ids.Id, name: []const u8) anyerror!void {
        var text: [36]u8 = undefined;
        var out: [36]u8 = undefined;
        _ = try single(of(context), rows.rename, &.{ ids.text(ledger, &text), name }, &out) orelse return error.NotFound;
    }

    // coverage: off
    fn importLegacy(context: *anyopaque, name: []const u8) anyerror!bool {
        var out: [36]u8 = undefined;
        const self = of(context);
        // As long as the data take: the usual limits come back after.
        const conn = try self.connection();
        const usual = conn.timeouts;
        try conn.setTimeouts(usual.unlimited());
        defer conn.setTimeouts(usual) catch {};
        const made = try single(self, rows.import_legacy, &.{name}, &out) orelse return false;
        return made.len > 0;
    }

    // coverage: off
    fn removeLedger(context: *anyopaque, ledger: ids.Id) anyerror!void {
        var text: [36]u8 = undefined;
        try call(of(context), rows.remove_ledger, &.{ids.text(ledger, &text)});
    }

    // coverage: off
    fn settings(context: *anyopaque, scratch: Allocator) anyerror![]const Named {
        return list(of(context), scratch, Listing(Named, 2, rows.setting, rows.settings), &.{});
    }

    // coverage: off
    fn keepSettings(context: *anyopaque, given: []const Named) anyerror!void {
        for (given) |one| try call(of(context), rows.keep_setting, &.{ one.name, one.value });
    }
};

/// The name of the user of the connection, copied to `out`; null when it is no user of `dracma`.
// coverage: off
fn named(conn: *persistence.Connection, out: []u8) !?[]const u8 {
    var answered = try conn.query(rows.who, &.{});
    defer answered.finish();
    const row = try answered.next() orelse return null;
    const value = row.text(0);
    const size = @min(value.len, out.len);
    @memcpy(out[0..size], value[0..size]);
    return out[0..size];
}

/// The error of the port for what the server refused, or `err` as it is.
// coverage: off
fn settled(conn: *persistence.Connection, err: anyerror) anyerror {
    if (err != error.Postgres) return err;
    return rows.refused(conn.lastCode()) orelse {
        logger.warn(module_name, "access refused by the server: {s}", .{conn.lastCode()});
        return err;
    };
}

/// `settled`, on the connection of the session: once it fell, the session is over.
// coverage: off
fn ended(conn: *persistence.Connection, err: anyerror) anyerror {
    return if (conn.broken) error.Expired else settled(conn, err);
}

/// Writes with `sql`, dropping what it answers.
// coverage: off
fn call(self: *PostgresAccessDirectory, sql: []const u8, params: []const persistence.Param) !void {
    const conn = try self.writing();
    conn.exec(sql, params) catch |err| return ended(conn, err);
}

/// Writes with `sql`: the first column of the first row, copied to `out`; null when there is no row.
// coverage: off
fn single(self: *PostgresAccessDirectory, sql: []const u8, params: []const persistence.Param, out: *[36]u8) !?[]const u8 {
    const conn = try self.writing();
    var answered = conn.query(sql, params) catch |err| return ended(conn, err);
    defer answered.finish();
    const row = (answered.next() catch |err| return ended(conn, err)) orelse return null;
    const value = row.text(0);
    const size = @min(value.len, out.len);
    @memcpy(out[0..size], value[0..size]);
    // What was written may still be refused after its row.
    answered.end() catch |err| return ended(conn, err);
    return out[0..size];
}

/// A query of a list: its SQL, and how its first `width` cells make a `T`.
fn Listing(comptime T: type, comptime width: usize, comptime map: fn (Allocator, [width][]const u8) rows.Error!T, comptime sql: []const u8) type {
    return struct {
        const Item = T;
        const size = width;
        const mapped = map;
        const text = sql;
    };
}

/// Every row of the query `Q`, mapped.
// coverage: off
fn list(self: *PostgresAccessDirectory, scratch: Allocator, comptime Q: type, params: []const persistence.Param) ![]const Q.Item {
    self.guard.lockUncancelable(self.io);
    defer self.guard.unlock(self.io);
    const conn = try self.connection();
    var found: std.ArrayList(Q.Item) = .empty;
    var answered = conn.query(Q.text, params) catch |err| return ended(conn, err);
    defer answered.finish();
    while (answered.next() catch |err| return ended(conn, err)) |row| {
        var cells: [Q.size][]const u8 = undefined;
        for (&cells, 0..) |*cell, at| cell.* = row.text(at);
        try found.append(scratch, try Q.mapped(scratch, cells));
    }
    return found.items;
}
