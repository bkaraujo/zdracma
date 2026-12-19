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
            const theirs = "(select cod_ledger from finance.ledger_member m join app.app_user u on u.id_user = m.cod_user " ++
                "where u.txt_login = $1)";
            owner.exec("delete from finance.transaction_split where cod_ledger in " ++ theirs, &.{self.login(at)}) catch {};
            owner.exec("delete from finance.ledger where id_ledger in " ++ theirs, &.{self.login(at)}) catch {};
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

const books = @import("infrastructure/ui/shell/book.zig");
const stores = @import("application/ports/ledger_store.zig");
const FinanceLedger = @import("infrastructure/persistence/finance_ledger.zig").FinanceLedger;

/// What of a ledger a reload must give back the same.
const Print = struct {
    accounts: usize = 0,
    names: u64 = 0,
    transactions: usize = 0,
    legs: usize = 0,
    cents: i64 = 0,
    budget: usize = 0,
    planned: i64 = 0,
    groups: usize = 0,
    projects: usize = 0,
    archived: usize = 0,
    items: usize = 0,
    expected: i64 = 0,
    rules: usize = 0,
    closed: ?@import("domain/shared/date.zig").YearMonth = null,

    fn of(book: *const books.Book) Print {
        const ledger = book.ledger();
        var print: Print = .{ .accounts = ledger.chart.accounts.count(), .closed = ledger.closed };
        for (ledger.chart.accounts.values()) |account| print.names +%= std.hash.Wyhash.hash(0, account.name);
        print.transactions = ledger.transactions.all().len;
        for (ledger.transactions.all()) |transaction| {
            print.legs += transaction.legs.len;
            for (transaction.legs) |leg| print.cents += leg.amount.cents;
        }
        for (ledger.budgets.years.values()) |year| {
            print.budget += year.len;
            for (year) |each| print.planned += each.amount.cents;
        }
        print.groups = ledger.projects.groups.count();
        print.projects = ledger.projects.projects.count();
        print.archived = ledger.projects.archived.count();
        print.items = ledger.projects.items.count();
        for (ledger.projects.items.values()) |item| print.expected += item.expected.cents;
        print.rules = ledger.rules.map.count();
        return print;
    }
};

/// A store that counts the changes it did not keep.
const Counting = struct {
    inner: stores.LedgerStore,
    failures: u32 = 0,

    fn store(self: *Counting) stores.LedgerStore {
        return .{ .context = self, .load_fn = load, .persist_fn = persist };
    }

    fn load(context: *anyopaque, a: std.mem.Allocator, ledger: @import("domain/shared/id.zig").Id) anyerror!@import("domain/replication/replica.zig").Replica {
        const self: *Counting = @ptrCast(@alignCast(context));
        return self.inner.load(a, ledger);
    }

    fn persist(context: *anyopaque, scratch: std.mem.Allocator, replica: *const @import("domain/replication/replica.zig").Replica, payloads: []const @import("domain/replication/event.zig").Payload) anyerror!void {
        const self: *Counting = @ptrCast(@alignCast(context));
        self.inner.persist(scratch, replica, payloads) catch |err| {
            self.failures += 1;
            std.debug.print("not kept ({t}): {t}\n", .{ err, payloads[0] });
            return err;
        };
    }
};

fn accountNamed(book: *const books.Book, name: []const u8) !@import("domain/shared/id.zig").Id {
    for (book.ledger().chart.accounts.values()) |account| {
        if (std.mem.eql(u8, account.name, name)) return account.id;
    }
    return error.NoAccount;
}

fn transactionNamed(book: *const books.Book, name: []const u8) !@import("domain/shared/id.zig").Id {
    for (book.ledger().transactions.all()) |transaction| {
        if (std.mem.eql(u8, transaction.shown(), name)) return transaction.id;
    }
    return error.NoTransaction;
}

test "the ledger chosen is read from and kept in the database, as its user; a reader's change is undone" {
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
    for (0..2) |at| _ = try alice.createUser(user{ .login = people.login(at), .name = "Someone", .password = "pencil12", .repeat = "pencil12" });
    _ = try alice.signIn(people.login(0), "pencil12");
    _ = try bob.signIn(people.login(1), "pencil12");
    try std.testing.expect(try alice.createLedger(scratch, "Casa") == null);
    const ledger = (try alice.ledgers(scratch))[0];
    try std.testing.expect(try alice.invite(ledger.id, people.login(1), .reader) == null);
    try std.testing.expect(try bob.answer((try bob.invitations(scratch))[0].id, true) == null);

    // Alice fills it as the screens do: every change is kept, and a book opened again reads the same ledger.
    var alice_ledger: FinanceLedger = .{ .directory = &alice_directory };
    var counting: Counting = .{ .inner = alice_ledger.store() };
    var book = try books.Book.attach(gpa, io, counting.store(), ledger.id);
    defer book.close();
    try std.testing.expect(alice_ledger.writable);
    try std.testing.expectEqual(5, book.ledger().chart.accounts.count());
    const actions = @import("infrastructure/ui/shell/actions.zig");
    const today = actions.today(io);
    try @import("infrastructure/ui/shell/sample.zig").fill(&book, scratch, today);

    const ids = @import("domain/shared/id.zig");
    try book.write(scratch, &.{.{ .rule_saved = .{ .id = ids.random(io), .prefix = "POSTO", .category = try accountNamed(&book, "Combustível") } }});
    try std.testing.expect(try actions.deleteTransaction(&book, scratch, try transactionNamed(&book, "Corridas")) == null);
    const restaurants = try accountNamed(&book, "Restaurantes");
    try std.testing.expect(try actions.deleteAccount(&book, scratch, .{ .account = restaurants, .rebase = try accountNamed(&book, "Supermercado") }) == null);
    const appliances = try accountNamed(&book, "Eletrodomésticos");
    try std.testing.expect(try actions.deleteAccount(&book, scratch, .{ .account = appliances, .rebase = try accountNamed(&book, "Cursos") }) == null);
    const date = @import("domain/shared/date.zig");
    try actions.close(&book, scratch, date.plus(date.monthOf(today), -6));
    try std.testing.expectEqual(0, counting.failures);

    const kept: Print = .of(&book);
    try std.testing.expect(kept.transactions > 50 and kept.budget > 0 and kept.items > 0 and kept.rules == 1 and kept.archived == 1);
    var again = try books.Book.attach(gpa, io, alice_ledger.store(), ledger.id);
    defer again.close();
    try std.testing.expectEqualDeep(kept, Print.of(&again));

    // Bob reads the same ledger; what he tries to write is refused by the database, said, and undone.
    var text: [36]u8 = undefined;
    var bob_ledger: FinanceLedger = .{ .directory = &bob_directory };
    var seen = try books.Book.attach(gpa, io, bob_ledger.store(), ledger.id);
    defer seen.close();
    try std.testing.expect(!bob_ledger.writable);
    try std.testing.expectEqualDeep(kept, Print.of(&seen));
    _ = try actions.saveGroup(&seen, scratch, ids.random(io), "Dele");
    try std.testing.expectEqualStrings(books.denied, seen.notice.text());
    try std.testing.expectEqualDeep(kept, Print.of(&seen));
    bob_ledger.writable = true;
    _ = try actions.saveGroup(&seen, scratch, ids.random(io), "Dele");
    try std.testing.expectEqualStrings(books.denied, seen.notice.text());
    try std.testing.expectEqualDeep(kept, Print.of(&seen));

    // A ledger with all that in it goes whole when its owner removes it.
    try std.testing.expect(try alice.removeLedger(ledger.id, "Casa", "Casa") == null);
    try std.testing.expectEqual(0, try count(owner, "select count(*) from finance.account where cod_ledger = $1", &.{ids.text(ledger.id, &text)}));
}

/// The tables of the Java dracma that the import reads, with only the columns it reads, and one of each row.
const java_tables = [_][]const u8{
    "create table public.ledger (dat_closed_until date)",
    "create table public.account (id_account char(36), num_sequence bigint, cod_parent char(36), txt_name varchar(60), " ++
        "txt_type varchar(20), flg_opening_equity numeric(1), num_closing_day numeric(2), num_due_day numeric(2), " ++
        "flg_inactive numeric(1), tms_created_at timestamp, tms_updated_at timestamp)",
    "create table public.transaction (id_transaction char(36), num_installment_total numeric(3), dat_posted_on date, " ++
        "txt_name varchar(80), txt_description varchar(80), txt_note varchar(500), tms_created_at timestamp, tms_updated_at timestamp)",
    "create table public.transaction_split (id_split char(36), cod_transaction char(36), cod_account char(36), num_split numeric(3), " ++
        "dec_amount numeric(12, 2), num_installment numeric(3), dat_installment_due date, flg_realized numeric(1), " ++
        "flg_reversal numeric(1), txt_memo varchar(80), cod_item char(36), tms_created_at timestamp, tms_updated_at timestamp)",
    "create table public.project (id_project char(36), txt_name varchar(60), tms_created_at timestamp, tms_updated_at timestamp)",
    "create table public.project_group (id_group char(36), txt_name varchar(60), tms_created_at timestamp, tms_updated_at timestamp)",
    "create table public.project_group_member (cod_project char(36), cod_group char(36), tms_created_at timestamp)",
    "create table public.project_item (id_item char(36), cod_project char(36), cod_account char(36), txt_description varchar(80), " ++
        "dec_amount numeric(12, 2), tms_created_at timestamp, tms_updated_at timestamp)",
    "create table public.budget (id_budget char(36), num_year numeric(4), tms_created_at timestamp, tms_updated_at timestamp)",
    "create table public.budget_item (cod_budget char(36), cod_account char(36), num_month numeric(2), dec_amount numeric(12, 2))",
    "create table public.category_rule (id_rule char(36), txt_prefix varchar(80), cod_account char(36), num_uses numeric(9), " ++
        "tms_created_at timestamp, tms_updated_at timestamp)",
};

/// `0000…000n`, as the Java writes its ids.
fn uid(comptime n: u8) []const u8 {
    return std.fmt.comptimePrint("'00000000-0000-0000-0000-{d:0>12}'", .{n});
}

const java_rows = [_][]const u8{
    "insert into public.ledger values ('2026-01-31')",
    "insert into public.account values " ++
        "(" ++ uid(1) ++ ", 1, null, 'ASSET', 'ASSET', 0, null, null, 0, now(), now()), " ++
        "(" ++ uid(2) ++ ", 2, null, 'LIABILITY', 'LIABILITY', 0, null, null, 0, now(), now()), " ++
        "(" ++ uid(3) ++ ", 3, null, 'EQUITY', 'EQUITY', 0, null, null, 0, now(), now()), " ++
        "(" ++ uid(4) ++ ", 4, null, 'INCOME', 'INCOME', 0, null, null, 0, now(), now()), " ++
        "(" ++ uid(5) ++ ", 5, null, 'EXPENSE', 'EXPENSE', 0, null, null, 0, now(), now()), " ++
        "(" ++ uid(6) ++ ", 6, " ++ uid(1) ++ ", 'Banco', 'BANK', 0, null, null, 0, now(), now()), " ++
        "(" ++ uid(7) ++ ", 7, " ++ uid(5) ++ ", 'Mercado', 'EXPENSE', 0, null, null, 0, now(), now())",
    "insert into public.transaction values (" ++ uid(8) ++ ", 1, '2026-02-10', 'COMPRA', 'Mercado', null, now(), now())",
    "insert into public.project values (" ++ uid(9) ++ ", 'Casa', now(), now())",
    "insert into public.project_group values (" ++ uid(10) ++ ", 'Obras', now(), now())",
    "insert into public.project_group_member values (" ++ uid(9) ++ ", " ++ uid(10) ++ ", now())",
    "insert into public.project_item values (" ++ uid(11) ++ ", " ++ uid(9) ++ ", " ++ uid(7) ++ ", 'Feira', 300.00, now(), now())",
    "insert into public.transaction_split values " ++
        "(" ++ uid(12) ++ ", " ++ uid(8) ++ ", " ++ uid(6) ++ ", 1, -120.50, null, null, 1, 0, null, null, now(), now()), " ++
        "(" ++ uid(13) ++ ", " ++ uid(8) ++ ", " ++ uid(7) ++ ", 2, 120.50, null, null, 1, 0, null, " ++ uid(11) ++ ", now(), now())",
    "insert into public.budget values (" ++ uid(14) ++ ", 2026, now(), now())",
    "insert into public.budget_item values (" ++ uid(14) ++ ", " ++ uid(7) ++ ", 2, 500.00)",
    "insert into public.category_rule values (" ++ uid(15) ++ ", 'COMPRA', " ++ uid(7) ++ ", 3, now(), now())",
};

fn dropJava(owner: *pg.Connection) void {
    owner.exec("delete from app.legacy_import", &.{}) catch {};
    for (java_tables) |sql| {
        const name = std.mem.sliceTo(sql["create table ".len..], ' ');
        var buffer: [96]u8 = undefined;
        owner.exec(std.fmt.bufPrint(&buffer, "drop table if exists {s}", .{name}) catch continue, &.{}) catch {};
    }
}

test "the data of the Java become, once, a ledger of the first user that signs in" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    const server: Server = try .init(scratch);
    const owner = try server.owner();
    defer owner.close();
    _ = try migrator.migrate(gpa, owner);
    const people: People = try .init();
    defer people.drop(owner);
    if (try count(owner, "select count(*) from pg_tables where schemaname = 'public' and tablename = 'account'", &.{}) != 0) {
        return error.SkipZigTest; // a database of the Java: not touched
    }
    dropJava(owner);
    defer dropJava(owner);

    var directory: PostgresAccessDirectory = .{ .gpa = gpa, .io = io, .options = server.options };
    defer directory.deinit();
    const alice: AccessUseCase = .{ .directory = directory.directory() };
    const user = @import("domain/access/access.zig").NewUser;
    _ = try alice.createUser(user{ .login = people.login(0), .name = "Someone", .password = "pencil12", .repeat = "pencil12" });
    _ = try alice.signIn(people.login(0), "pencil12");

    // With no tables of the Java there is nothing to import, and it is not tried again.
    try std.testing.expect(!try alice.importLegacy());
    try std.testing.expectEqual(1, try count(owner, "select count(*) from app.legacy_import where cod_ledger is null", &.{}));
    try owner.exec("delete from app.legacy_import", &.{});

    for (java_tables) |sql| try owner.exec(sql, &.{});
    for (java_rows) |sql| try owner.exec(sql, &.{});
    try std.testing.expect(try alice.importLegacy());
    try std.testing.expect(!try alice.importLegacy());
    const ledgers = try alice.ledgers(scratch);
    try std.testing.expectEqual(1, ledgers.len);
    try std.testing.expectEqualStrings(@import("domain/access/access.zig").legacy_ledger, ledgers[0].name);
    try std.testing.expectEqual(.owner, ledgers[0].role);

    var finance: FinanceLedger = .{ .directory = &directory };
    var book = try books.Book.attach(gpa, io, finance.store(), ledgers[0].id);
    defer book.close();
    const print: Print = .of(&book);
    try std.testing.expectEqual(7, print.accounts);
    try std.testing.expectEqual(1, print.transactions);
    try std.testing.expectEqual(2, print.legs);
    try std.testing.expectEqual(1, print.budget);
    try std.testing.expectEqual(50000, print.planned);
    try std.testing.expectEqual(1, print.groups);
    try std.testing.expectEqual(1, print.projects);
    try std.testing.expectEqual(1, print.items);
    try std.testing.expectEqual(30000, print.expected);
    try std.testing.expectEqual(1, print.rules);
    try std.testing.expectEqual(2026, print.closed.?.year);
    try std.testing.expectEqual(0, try count(owner, "select count(*) from public.account where txt_name = 'Banco' and num_sequence <> 6", &.{}));
}
