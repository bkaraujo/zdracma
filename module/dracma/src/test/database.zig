//! The schemas against a live PostgreSQL: the migrations, the claim, and the wall between the ledgers, tried as the users
//! themselves. Not in `all.zig`: it needs a server (`zig build test-database`, and the `database` job of the CI).
//! `DRACMA_TEST_DB_PASSWORD` turns it on; `DRACMA_TEST_DB_USER` and `DRACMA_TEST_DB_NAME` (both `dracma_test` by
//! default) name an owner of the database that can create roles, on `localhost:5432`. The users it makes are dropped at the
//! end; the schemas stay.
const std = @import("std");
const gpa = std.testing.allocator;
const io = std.testing.io;
const expectError = std.testing.expectError;

const pg = @import("commons/persistence/driver/postgresql.zig");
const claim = @import("infrastructure/persistence/schema/claim.zig");
const migrations = @import("infrastructure/persistence/schema/migrations.zig");
const migrator = @import("infrastructure/persistence/schema/migrator.zig");
const provisioning = @import("infrastructure/persistence/schema/provisioning.zig");
const PostgresAccessDirectory = @import("infrastructure/persistence/postgres_access_directory.zig").PostgresAccessDirectory;
const AccessUseCase = @import("application/usecases/access_use_case.zig").AccessUseCase;

const Server = struct {
    options: pg.Options,

    /// The settings of the server live in `a`.
    fn init(a: std.mem.Allocator) !Server {
        const password = std.testing.environ.getAlloc(a, "DRACMA_TEST_DB_PASSWORD") catch return error.SkipZigTest;
        return .{ .options = .{
            .database = try variable(a, "DRACMA_TEST_DB_NAME"),
            .user = try variable(a, "DRACMA_TEST_DB_USER"),
            .password = password,
        } };
    }

    fn owner(self: *const Server) !*pg.Connection {
        return pg.Connection.open(gpa, io, self.options);
    }

    fn as(self: *const Server, login: []const u8, password: []const u8) !*pg.Connection {
        var options = self.options;
        options.user = login;
        options.password = password;
        return pg.Connection.open(gpa, io, options);
    }
};

fn variable(a: std.mem.Allocator, name: []const u8) ![]const u8 {
    return std.testing.environ.getAlloc(a, name) catch |err| switch (err) {
        error.EnvironmentVariableMissing => "dracma_test",
        else => err,
    };
}

/// The first column of the first row, as an integer.
fn count(connection: *pg.Connection, sql: []const u8, params: []const pg.Param) !i64 {
    var rows = try connection.query(sql, params);
    defer rows.finish();
    const row = try rows.next() orelse return error.NoRow;
    return std.fmt.parseInt(i64, row.text(0), 10);
}

/// The first column of the first row, copied into `out`.
fn single(connection: *pg.Connection, sql: []const u8, params: []const pg.Param, out: []u8) ![]const u8 {
    var rows = try connection.query(sql, params);
    defer rows.finish();
    const row = try rows.next() orelse return error.NoRow;
    const text = row.text(0);
    @memcpy(out[0..text.len], text);
    return out[0..text.len];
}

test "migrates what is missing once; again, there is nothing to do" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    const connection = try server.owner();
    defer connection.close();
    _ = try migrator.migrate(gpa, connection);
    try std.testing.expectEqual(0, try migrator.migrate(gpa, connection));
    try std.testing.expectEqual(@as(i64, migrations.all.len), try count(connection, "select count(*) from app.migration", &.{}));
}

test "standalone holds the database alone; servers share it" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    const first = try server.owner();
    try claim.take(first, .exclusive);
    const second = try server.owner();
    defer second.close();
    try expectError(claim.Error.DatabaseInUse, claim.take(second, .exclusive));
    try expectError(claim.Error.DatabaseInUse, claim.take(second, .shared));
    first.close();

    // The server lets the claim go once it sees the connection closed: a moment after.
    var tries: usize = 0;
    while (claim.take(second, .shared)) |_| break else |err| {
        tries += 1;
        if (tries == 50) return err;
        try second.exec("select pg_sleep(0.02)", &.{});
    }
    const third = try server.owner();
    defer third.close();
    try claim.take(third, .shared);
    const fourth = try server.owner();
    defer fourth.close();
    try expectError(claim.Error.DatabaseInUse, claim.take(fourth, .exclusive));
}

/// Three users of a run, `t<hex>_<name>`, dropped at the end.
const People = struct {
    names: [3][32]u8 = undefined,
    lengths: [3]usize = undefined,

    fn init() !People {
        var tag: [4]u8 = undefined;
        io.random(&tag);
        var people: People = .{};
        for (&people.names, &people.lengths, [_][]const u8{ "alice", "bob", "carol" }) |*name, *length, who| {
            length.* = (try std.fmt.bufPrint(name, "t{s}_{s}", .{ &std.fmt.bytesToHex(tag, .lower), who })).len;
        }
        return people;
    }

    fn login(self: *const People, at: usize) []const u8 {
        return self.names[at][0..self.lengths[at]];
    }

    fn drop(self: *const People, owner: *pg.Connection) void {
        for (0..3) |at| {
            owner.exec("delete from finance.ledger where id_ledger in (select cod_ledger from finance.ledger_member m " ++
                "join app.app_user u on u.id_user = m.cod_user where u.txt_login = $1)", &.{self.login(at)}) catch {};
            owner.exec("delete from app.app_user where txt_login = $1", &.{self.login(at)}) catch {};
            var sql: [96]u8 = undefined;
            owner.exec(std.fmt.bufPrint(&sql, "drop role if exists \"{s}\"", .{self.login(at)}) catch continue, &.{}) catch {};
        }
    }
};

const insert_transaction = "insert into finance.transaction (cod_ledger, id_transaction, num_installment_total, dat_posted_on, " ++
    "txt_name) values ($1, gen_random_uuid(), 1, current_date, 'x')";

test "a user sees and writes only the ledgers it is in, as its role says" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    const owner = try server.owner();
    defer owner.close();
    _ = try migrator.migrate(gpa, owner);
    const people: People = try .init();
    defer people.drop(owner);
    for (0..3) |at| try provisioning.createUser(owner, io, people.login(at), "Someone", "pencil");

    const alice = try server.as(people.login(0), "pencil");
    defer alice.close();
    const bob = try server.as(people.login(1), "pencil");
    defer bob.close();
    const carol = try server.as(people.login(2), "pencil");
    defer carol.close();
    try expectError(pg.Error.AuthenticationFailed, server.as(people.login(2), "wrong"));

    var ledger_buffer: [36]u8 = undefined;
    const ledger = try single(alice, "select finance.create_ledger('Casa')", &.{}, &ledger_buffer);
    try alice.exec(insert_transaction, &.{ledger});
    try alice.exec("insert into app.user_preference (cod_user, txt_name, txt_value) values (app.current_user_id(), 'theme', 'dark')", &.{});
    try std.testing.expectEqual(5, try count(alice, "select count(*) from finance.account", &.{}));

    // Bob is not in it: he sees nothing and cannot write into it, nor invite himself.
    try std.testing.expectEqual(0, try count(bob, "select count(*) from finance.account", &.{}));
    try std.testing.expectEqual(0, try count(bob, "select count(*) from app.user_preference", &.{}));
    try expectError(pg.Error.Postgres, bob.exec(insert_transaction, &.{ledger}));
    try expectError(pg.Error.Postgres, bob.exec("select finance.invite($1, $2, 'EDITOR')", &.{ ledger, people.login(1) }));
    try expectError(pg.Error.Postgres, bob.exec("insert into finance.ledger_member values ($1, app.current_user_id(), 'OWNER')", &.{ledger}));

    // Invited as a reader, he reads after accepting, and still does not write; Carol cannot take his invitation.
    var invite_buffer: [36]u8 = undefined;
    const invite = try single(alice, "select finance.invite($1, $2, 'READER')", &.{ ledger, people.login(1) }, &invite_buffer);
    try expectError(pg.Error.Postgres, carol.exec("select finance.answer_invite($1, true)", &.{invite}));
    try bob.exec("select finance.answer_invite($1, true)", &.{invite});
    try std.testing.expectEqual(5, try count(bob, "select count(*) from finance.account", &.{}));
    try std.testing.expectEqual(1, try count(bob, "select count(*) from finance.transaction", &.{}));
    try expectError(pg.Error.Postgres, bob.exec(insert_transaction, &.{ledger}));
    try std.testing.expectEqual(0, try count(bob, "with changed as (update finance.account set txt_name = 'y' returning 1) " ++
        "select count(*) from changed", &.{}));
    try std.testing.expectEqual(0, try count(bob, "select count(*) from app.user_preference", &.{}));
    try std.testing.expectEqual(0, try count(carol, "select count(*) from finance.ledger", &.{}));

    // He leaves, and sees nothing again; Alice cannot be taken out.
    try bob.exec("select finance.remove_member($1, app.current_user_id())", &.{ledger});
    try std.testing.expectEqual(0, try count(bob, "select count(*) from finance.account", &.{}));
    try expectError(pg.Error.Postgres, alice.exec("select finance.remove_member($1, app.current_user_id())", &.{ledger}));
}

fn key(refused: anytype) []const u8 {
    return if (refused) |found| found.key else "";
}

test "the screens of access, through the use case and the directory, as the users themselves" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    const server: Server = try .init(scratch);
    const owner = try server.owner();
    defer owner.close();
    _ = try migrator.migrate(gpa, owner);
    const people: People = try .init();
    defer people.drop(owner);

    var alice_directory: PostgresAccessDirectory = .{ .gpa = gpa, .io = io, .options = server.options };
    defer alice_directory.deinit();
    var bob_directory: PostgresAccessDirectory = .{ .gpa = gpa, .io = io, .options = server.options };
    defer bob_directory.deinit();
    const alice: AccessUseCase = .{ .directory = alice_directory.directory() };
    const bob: AccessUseCase = .{ .directory = bob_directory.directory() };
    const user = @import("domain/access/access.zig").NewUser;

    for (0..2) |at| {
        try std.testing.expect(try alice.createUser(user{ .login = people.login(at), .name = "Someone", .password = "pencil12", .repeat = "pencil12" }) == null);
    }
    try std.testing.expectEqualStrings("access.user.exists", key(try alice.createUser(user{ .login = people.login(0), .name = "Again", .password = "pencil12", .repeat = "pencil12" })));
    try std.testing.expectEqualStrings("access.sign_in.refused", (try alice.signIn(people.login(0), "wrong123")).refused.key);
    try std.testing.expectEqualStrings("access.sign_in.refused", (try alice.signIn(server.options.user, server.options.password)).refused.key);
    try std.testing.expectEqualStrings("Someone", (try alice.signIn(people.login(0), "pencil12")).done.name);
    try std.testing.expectEqualStrings(people.login(1), (try bob.signIn(people.login(1), "pencil12")).done.login);

    try std.testing.expect(try alice.createLedger(scratch, "Casa") == null);
    try std.testing.expectEqualStrings("access.ledger.name.taken", key(try alice.createLedger(scratch, "casa")));
    const ledger = (try alice.ledgers(scratch))[0];
    try std.testing.expectEqual(@as(u32, 1), ledger.members);
    try std.testing.expectEqualStrings("access.invite.no_user", key(try alice.invite(ledger.id, "t_nobody", .editor)));
    try std.testing.expect(try alice.invite(ledger.id, people.login(1), .editor) == null);
    try std.testing.expectEqualStrings("access.invite.exists", key(try alice.invite(ledger.id, people.login(1), .reader)));
    try std.testing.expectEqualStrings(people.login(1), (try alice.pending(scratch, ledger.id))[0].login);
    try std.testing.expectEqual(@as(usize, 0), (try bob.ledgers(scratch)).len);
    try std.testing.expectEqualStrings("access.denied", key(try bob.rename(ledger.id, "Minha")));

    const invitation = (try bob.invitations(scratch))[0];
    try std.testing.expectEqualStrings("Casa", invitation.ledger);
    try std.testing.expect(try bob.answer(invitation.id, true) == null);
    try std.testing.expectEqualStrings("access.invitation.gone", key(try bob.answer(invitation.id, true)));
    try std.testing.expectEqual(@as(u32, 2), (try bob.ledgers(scratch))[0].members);
    const seen = try bob.members(scratch, ledger.id);
    try std.testing.expectEqual(@as(usize, 2), seen.len);
    try std.testing.expect(!seen[0].me and seen[1].me);
    try std.testing.expectEqualStrings("access.denied", key(try bob.removeMember(ledger.id, seen[0].user)));
    try std.testing.expectEqualStrings("access.denied", key(try bob.removeLedger(ledger.id, "Casa", "Casa")));

    try std.testing.expect(try alice.rename(ledger.id, "Lar") == null);
    try std.testing.expectEqualStrings("Lar", (try bob.ledgers(scratch))[0].name);
    try std.testing.expect(try alice.removeMember(ledger.id, seen[1].user) == null);
    try std.testing.expectEqual(@as(usize, 0), (try bob.ledgers(scratch)).len);
    try std.testing.expect(try alice.removeLedger(ledger.id, "Lar", "Lar") == null);
    try std.testing.expectEqual(@as(usize, 0), (try alice.ledgers(scratch)).len);
    alice.signOut();
    try expectError(error.NotSignedIn, alice.ledgers(scratch));
}
