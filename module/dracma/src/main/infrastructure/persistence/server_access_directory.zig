//! Adapter of the port `AccessDirectory` for the server mode: the database does not know who asks. The connection is one
//! of the shared pool, logged in as the owner of the database (whom the policies do not hold), taken by the transaction
//! of the request at its first statement (`Link`); the user is the actor the guard of the route found, and every query
//! names it: a user reads and writes only what is its own, or of a ledger it is in, as its role there allows. The use
//! case checks the actor before; these queries keep to it again. The password of a user of the server is an argon2id
//! hash in `app.app_user`, worked out with no connection held: Entrar reads the hash and gives the connection back
//! before it checks it, Criar usuário hashes before it takes one. The password is never kept, logged or sent to the
//! database. A user the standalone mode made before it kept the hash has only its role of PostgreSQL: the first time, it
//! signs in as that role (`asRole`), and the hash is kept from then on.
const std = @import("std");
const Allocator = std.mem.Allocator;

const directories = @import("application/ports/access_directory.zig");
const concurrency = @import("commons/concurrency.zig");
const logger = @import("commons/logger.zig");
const persistence = @import("commons/persistence.zig");
const pg = persistence.postgresql;
const access = @import("domain/access/access.zig");
const Named = @import("domain/preferences/settings.zig").Named;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const rows = @import("infrastructure/persistence/access_rows.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.persistence";

/// The cost of the hash: OWASP's for argon2id (19 MiB, two passes).
pub const hash_params = std.crypto.pwhash.argon2.Params.owasp_2id;
/// The hash of no password, of the same cost: what is checked for a CPF with none, so that the time of the answer does
/// not tell which ones are registered.
pub const no_hash = "$argon2id$v=19$m=19456,t=2,p=1$ztmjyQHrUspBeqHvGgtN9RXryurSslGsMaP9cFi9Trc$" ++
    "22VfWV/vZAXmyZlxLdrBpGq+nM1PYbnyPN4Ia537Pss";
/// The longest PHC string of an argon2id hash.
pub const hash_max = 128;

/// The argon2id hash of `password`, written in `out`.
pub fn hashOf(gpa: Allocator, io: std.Io, password: []const u8, out: *[hash_max]u8) ![]const u8 {
    return std.crypto.pwhash.argon2.strHash(password, .{ .allocator = gpa, .params = hash_params }, out, io);
}

/// Whether `hash` is of `password`; an error when it is no hash.
pub fn matches(gpa: Allocator, io: std.Io, hash: []const u8, password: []const u8) !bool {
    std.crypto.pwhash.argon2.strVerify(hash, password, .{ .allocator = gpa }, io) catch |err| switch (err) {
        error.PasswordVerificationFailed => return false,
        else => return err,
    };
    return true;
}

/// The connection of the transaction of the request: taken from the pool at the first statement, given back by `release`
/// (which ends a transaction that only read) or by the end of the request.
pub const Link = struct {
    context: *anyopaque,
    acquire_fn: *const fn (*anyopaque) anyerror!*persistence.Connection,
    release_fn: *const fn (*anyopaque) void,

    pub fn acquire(self: Link) !*persistence.Connection {
        return self.acquire_fn(self.context);
    }

    pub fn release(self: Link) void {
        self.release_fn(self.context);
    }
};

/// The adapter for one request: its connection comes from `link`, and `me` is who asks.
pub const ServerAccessDirectory = struct {
    gpa: Allocator,
    io: std.Io,
    link: Link,
    /// How many work a hash out at once: each takes a thread and 19 MiB. None, all that come.
    gate: ?*concurrency.Gate = null,
    /// The database where a user with no hash signs in as its role (the user and the password are of who asks); none, it
    /// does not sign in.
    roles: ?pg.Options = null,
    /// The user of the session; null before it signs in (Entrar, Criar usuário).
    me: ?Id = null,
    /// The ledger of the route, for what has none of its own (revoke an invitation).
    ledger: ?Id = null,
    /// The login and the name of who signed in, for the session.
    login: [access.login_max]u8 = undefined,
    login_len: usize = 0,
    name: [4 * access.name_max]u8 = undefined,
    name_len: usize = 0,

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
    fn user(self: *const ServerAccessDirectory, out: *[36]u8) ![]const u8 {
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
            const right = try matches(self.gpa, self.io, known orelse no_hash, credentials.password);
            if (known == null) {
                if (kept == null or !try self.asRole(credentials)) return null;
                made = try hashOf(self.gpa, self.io, credentials.password, &hash);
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
    fn asRole(self: *ServerAccessDirectory, credentials: directories.Credentials) !bool {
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
    fn keepHash(self: *ServerAccessDirectory, login: []const u8, hash: []const u8) void {
        self.call(sql.keep_hash, &.{ login, hash }) catch |err| {
            logger.warn(module_name, "password hash not kept: {t}", .{err});
            return self.link.release();
        };
        logger.trace(module_name, "password hash kept for a user of the standalone mode", .{});
    }

    // coverage: off
    fn enter(self: *ServerAccessDirectory) !?concurrency.Gate.Pass {
        const gate = self.gate orelse return null;
        return try gate.enter();
    }

    // coverage: off
    fn leave(self: *ServerAccessDirectory, pass: ?concurrency.Gate.Pass) void {
        const gate = self.gate orelse return;
        if (pass) |taken| gate.leave(taken);
    }

    /// `hash` is null for a user with no password of the server.
    const Stored = struct { user: Id, hash: ?[]const u8 };

    /// The id, the name (into `self.name`) and the hash (into `out`) of `login`, read with the connection given back
    /// right after; null for a login that is no user.
    // coverage: off
    fn stored(self: *ServerAccessDirectory, login: []const u8, out: *[hash_max]u8) !?Stored {
        defer self.link.release();
        const conn = try self.link.acquire();
        var answered = conn.query(sql.find_user, &.{login}) catch |err| return settled(conn, err);
        defer answered.finish();
        const row = (answered.next() catch |err| return settled(conn, err)) orelse return null;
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
            break :hashed try hashOf(self.gpa, self.io, spec.password, &out);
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
    fn call(self: *ServerAccessDirectory, text: []const u8, params: []const persistence.Param) !void {
        const conn = try self.link.acquire();
        conn.exec(text, params) catch |err| return settled(conn, err);
    }

    /// The first column of the first row, copied to `out`; null when there is no row.
    // coverage: off
    fn single(self: *ServerAccessDirectory, text: []const u8, params: []const persistence.Param, out: *[36]u8) !?[]const u8 {
        const conn = try self.link.acquire();
        var answered = conn.query(text, params) catch |err| return settled(conn, err);
        defer answered.finish();
        const row = (answered.next() catch |err| return settled(conn, err)) orelse return null;
        const value = row.text(0);
        const size = @min(value.len, out.len);
        @memcpy(out[0..size], value[0..size]);
        // What was written may still be refused after its row.
        answered.end() catch |err| return settled(conn, err);
        return out[0..size];
    }

    /// Every row of `text`, its first `width` cells mapped to a `T`.
    // coverage: off
    // parameters: 7
    fn list(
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
        var answered = conn.query(text, params) catch |err| return settled(conn, err);
        defer answered.finish();
        while (answered.next() catch |err| return settled(conn, err)) |row| {
            var cells: [width][]const u8 = undefined;
            for (&cells, 0..) |*cell, at| cell.* = row.text(at);
            try found.append(scratch, try map(scratch, cells));
        }
        return found.items;
    }
};

/// The error of the port for what the server refused, or `err` as it is.
// coverage: off
fn settled(conn: *persistence.Connection, err: anyerror) anyerror {
    if (err != error.Postgres) return err;
    return rows.refused(conn.lastCode()) orelse {
        logger.warn(module_name, "access refused by the server: {s}", .{conn.lastCode()});
        return err;
    };
}

/// The initial administrator of the server, as the configuration says it when the server starts: with a password, it
/// signs in with it (the row is made the first time); with none, it has no hash and nobody signs in as it.
// coverage: off
pub fn keepInitialAdmin(gpa: Allocator, io: std.Io, conn: *persistence.Connection, password: []const u8) !void {
    if (password.len == 0) {
        try conn.exec(sql.block_user, &.{access.initial_admin_cpf});
        return logger.info(module_name, "initial administrator blocked: no password configured", .{});
    }
    var out: [hash_max]u8 = undefined;
    const hash = try hashOf(gpa, io, password, &out);
    try conn.exec(sql.keep_admin, &.{ access.initial_admin_cpf, hash });
    logger.info(module_name, "initial administrator ready", .{});
}

/// How `app.server_setting` names the pause between reloads.
const reload_pause_setting = "reload_pause_s";

/// The pause between reloads an administrator kept, in seconds; null when none did, or what is there is no pause.
// coverage: off
pub fn reloadPause(conn: *persistence.Connection) !?u32 {
    var answered = try conn.query(sql.setting, &.{reload_pause_setting});
    defer answered.finish();
    const row = try answered.next() orelse return null;
    return switch (@import("domain/access/reload.zig").typed(row.text(0))) {
        .done => |seconds| seconds,
        .refused => null,
    };
}

/// The SQL of the server: `$me` is always the user of the session, never something the client sends.
pub const sql = struct {
    pub const setting = "select num_value from app.server_setting where txt_name = $1";
    pub const keep_setting =
        \\insert into app.server_setting (txt_name, num_value) values ($1, $2)
        \\on conflict (txt_name) do update set num_value = excluded.num_value
    ;
    pub const find_user = "select id_user, txt_name, txt_password from app.app_user where txt_cpf = $1";
    pub const settings = "select txt_name, txt_value from app.user_preference where cod_user = $1 order by txt_name";
    pub const keep_preference =
        \\insert into app.user_preference (cod_user, txt_name, txt_value) values ($1, $2, $3)
        \\on conflict (cod_user, txt_name) do update set txt_value = excluded.txt_value, tms_updated_at = now()
    ;
    pub const block_user = "update app.app_user set txt_password = null where txt_cpf = $1";
    /// Only over none: a hash kept meanwhile stays.
    pub const keep_hash = "update app.app_user set txt_password = $2 where txt_cpf = $1 and txt_password is null";
    pub const keep_admin =
        \\insert into app.app_user (txt_cpf, txt_name, txt_password) values ($1, 'Administrador', $2)
        \\on conflict (txt_cpf) do update set txt_password = excluded.txt_password
    ;
    pub const keep_code =
        \\insert into app.signup_code (txt_cpf, txt_hash, tms_expires)
        \\values ($1, $2, now() + make_interval(secs => $3::integer))
        \\on conflict (txt_cpf) do update set txt_hash = excluded.txt_hash, tms_expires = excluded.tms_expires
    ;
    pub const use_code =
        \\delete from app.signup_code where txt_cpf = $1 and txt_hash = $2 and tms_expires > now() returning txt_cpf
    ;
    pub const create_user = "insert into app.app_user (txt_cpf, txt_name, txt_password) values ($1, $2, $3)";
    pub const ledgers =
        \\select l.id_ledger, l.txt_name, m.txt_role,
        \\    (select count(*) from finance.ledger_member o where o.cod_ledger = l.id_ledger)
        \\from finance.ledger l
        \\join finance.ledger_member m on m.cod_ledger = l.id_ledger and m.cod_user = $1
        \\order by l.txt_name, l.id_ledger
    ;
    pub const invitations =
        \\select i.id_invite, l.txt_name, u.txt_name, i.txt_role
        \\from finance.ledger_invite i
        \\join finance.ledger l on l.id_ledger = i.cod_ledger
        \\join app.app_user u on u.id_user = i.cod_invited_by
        \\where i.cod_user = $1 and i.txt_status = 'PENDING'
        \\order by i.tms_created_at
    ;
    pub const members =
        \\select u.id_user, u.txt_cpf, u.txt_name, m.txt_role, u.id_user = $2
        \\from finance.ledger_member m
        \\join app.app_user u on u.id_user = m.cod_user
        \\where m.cod_ledger = $1
        \\    and exists (select from finance.ledger_member me where me.cod_ledger = $1 and me.cod_user = $2)
        \\order by case m.txt_role when 'OWNER' then 0 when 'EDITOR' then 1 else 2 end, u.txt_name
    ;
    pub const pending =
        \\select i.id_invite, u.txt_cpf, i.txt_role, i.tms_created_at::date
        \\from finance.ledger_invite i
        \\join app.app_user u on u.id_user = i.cod_user
        \\where i.cod_ledger = $1 and i.txt_status = 'PENDING' and exists (select from finance.ledger_member me
        \\    where me.cod_ledger = $1 and me.cod_user = $2 and me.txt_role = 'OWNER')
        \\order by i.tms_created_at
    ;
    pub const create_ledger = "insert into finance.ledger (txt_name) values ($1) returning id_ledger";
    pub const add_owner = "insert into finance.ledger_member (cod_ledger, cod_user, txt_role) values ($1, $2, 'OWNER')";
    pub const add_roots =
        \\insert into finance.account (cod_ledger, id_account, num_sequence, txt_name, txt_type)
        \\select $1, gen_random_uuid(), root.num_order, root.txt_type, root.txt_type
        \\from (values (1, 'ASSET'), (2, 'LIABILITY'), (3, 'EQUITY'), (4, 'INCOME'), (5, 'EXPENSE')) as root (num_order, txt_type)
    ;
    /// Answers the invitation of the user; its ledger, or no row when it is no pending invitation of the user.
    pub const answer =
        \\update finance.ledger_invite
        \\set txt_status = case when $3::boolean then 'ACCEPTED' else 'DECLINED' end, tms_answered_at = now()
        \\where id_invite = $1 and cod_user = $2 and txt_status = 'PENDING'
        \\returning cod_ledger
    ;
    pub const join =
        \\insert into finance.ledger_member (cod_ledger, cod_user, txt_role)
        \\select cod_ledger, cod_user, txt_role from finance.ledger_invite where id_invite = $1 and cod_ledger = $2
    ;
    pub const find_guest = "select id_user from app.app_user where txt_cpf = $1";
    pub const is_member = "select cod_user from finance.ledger_member where cod_ledger = $1 and cod_user = $2";
    /// Only an owner of the ledger invites: no row otherwise.
    pub const invite =
        \\insert into finance.ledger_invite (cod_ledger, cod_user, cod_invited_by, txt_role)
        \\select $1, $2, $3, $4
        \\where exists (select from finance.ledger_member where cod_ledger = $1 and cod_user = $3 and txt_role = 'OWNER')
        \\returning id_invite
    ;
    pub const revoke =
        \\update finance.ledger_invite set txt_status = 'REVOKED', tms_answered_at = now()
        \\where id_invite = $1 and cod_ledger = $2 and txt_status = 'PENDING'
        \\    and exists (select from finance.ledger_member where cod_ledger = $2 and cod_user = $3 and txt_role = 'OWNER')
        \\returning id_invite
    ;
    /// An owner takes a member out; a member who is no owner leaves; an owner never leaves.
    pub const remove_member =
        \\delete from finance.ledger_member
        \\where cod_ledger = $1 and cod_user = $2 and txt_role <> 'OWNER' and ($2 = $3
        \\    or exists (select from finance.ledger_member o where o.cod_ledger = $1 and o.cod_user = $3 and o.txt_role = 'OWNER'))
        \\returning cod_user
    ;
    /// An owner or an editor renames.
    pub const rename =
        \\update finance.ledger set txt_name = $2, tms_updated_at = now()
        \\where id_ledger = $1 and exists (select from finance.ledger_member
        \\    where cod_ledger = $1 and cod_user = $3 and txt_role in ('OWNER', 'EDITOR'))
        \\returning id_ledger
    ;
    /// The ledger, if the user owns it, its row held first: who changes it holds that row before its legs, and removing in
    /// the other order would end in a deadlock.
    pub const owned =
        \\select l.id_ledger from finance.ledger l
        \\join finance.ledger_member m on m.cod_ledger = l.id_ledger and m.cod_user = $2 and m.txt_role = 'OWNER'
        \\where l.id_ledger = $1
        \\for update of l
    ;
    pub const remove_legs = "delete from finance.transaction_split where cod_ledger = $1";
    pub const remove_ledger = "delete from finance.ledger where id_ledger = $1";
    /// The role of the user in the ledger, for the guard of the routes; no row when it is not in it.
    pub const role_of = "select txt_role from finance.ledger_member where cod_ledger = $1 and cod_user = $2";
};
