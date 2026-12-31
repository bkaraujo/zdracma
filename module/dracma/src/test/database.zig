//! The schemas against a live PostgreSQL: the migrations, the claim, and the wall between the ledgers, tried as the users
//! themselves. Not in `all.zig`: it needs a server (`zig build test-database`, and the `database` job of the CI).
//! `DRACMA_TEST_DB_PASSWORD` turns it on; `DRACMA_TEST_DB_USER` and `DRACMA_TEST_DB_NAME` (both `dracma_test` by
//! default) name an owner of the database that can create roles, on `localhost:5432`. The users it makes are dropped at the
//! end; the schemas stay.
const std = @import("std");
const expectError = std.testing.expectError;
const gpa = std.testing.allocator;
const io = std.testing.io;

const AccessUseCase = @import("application/usecases/access_use_case.zig").AccessUseCase;
const concurrency = @import("commons/concurrency.zig");
const persistence = @import("commons/persistence.zig");
const pg = persistence.postgresql;
const PostgresAccessDirectory = @import("infrastructure/persistence/postgres_access_directory.zig").PostgresAccessDirectory;
const migrator = @import("infrastructure/persistence/schema/migrator.zig");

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

    fn owner(self: *const Server) !*persistence.Connection {
        return pg.PgConnection.open(gpa, io, self.options);
    }

    fn as(self: *const Server, login: []const u8, password: []const u8) !*persistence.Connection {
        var options = self.options;
        options.user = login;
        options.password = password;
        return pg.PgConnection.open(gpa, io, options);
    }
};

fn variable(a: std.mem.Allocator, name: []const u8) ![]const u8 {
    return std.testing.environ.getAlloc(a, name) catch |err| switch (err) {
        error.EnvironmentVariableMissing => "dracma_test",
        else => err,
    };
}

/// The first column of the first row, as an integer.
fn count(connection: *persistence.Connection, sql: []const u8, params: []const persistence.Param) !i64 {
    var rows = try connection.query(sql, params);
    defer rows.finish();
    const row = try rows.next() orelse return error.NoRow;
    return std.fmt.parseInt(i64, row.text(0), 10);
}

/// The first column of the first row, copied into `out`.
fn single(connection: *persistence.Connection, sql: []const u8, params: []const persistence.Param, out: []u8) ![]const u8 {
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

    const migrations = @import("infrastructure/persistence/schema/migrations.zig");
    try std.testing.expectEqual(@as(i64, migrations.all.len), try count(connection, "select count(*) from app.migration", &.{}));
}

test "standalone holds the database alone; servers share it" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    const first = try server.owner();

    const claim = @import("infrastructure/persistence/schema/claim.zig");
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

/// Three users of a run, each a CPF made of random digits (alice, bob and carol), dropped at the end.
const People = struct {
    names: [3][11]u8 = undefined,
    lengths: [3]usize = @splat(11),

    fn init() !People {
        var people: People = .{};
        for (&people.names) |*name| {
            var random: [9]u8 = undefined;
            io.random(&random);
            for (&random) |*digit| digit.* = '0' + digit.* % 10;
            name.* = cpfOf(random);
        }
        return people;
    }

    fn login(self: *const People, at: usize) []const u8 {
        return self.names[at][0..self.lengths[at]];
    }

    fn drop(self: *const People, owner: *persistence.Connection) void {
        for (0..3) |at| {
            const theirs = "(select cod_ledger from finance.ledger_member m join app.app_user u on u.id_user = m.cod_user " ++
                "where u.txt_cpf = $1)";
            owner.exec("delete from finance.transaction_split where cod_ledger in " ++ theirs, &.{self.login(at)}) catch {};
            owner.exec("delete from finance.ledger where id_ledger in " ++ theirs, &.{self.login(at)}) catch {};
            owner.exec("delete from app.app_user where txt_cpf = $1", &.{self.login(at)}) catch {};
            var sql: [96]u8 = undefined;
            owner.exec(std.fmt.bufPrint(&sql, "drop role if exists \"{s}\"", .{self.login(at)}) catch continue, &.{}) catch {};
        }
    }
};

/// The CPF of the nine digits `first`: they and their two check digits.
fn cpfOf(first: [9]u8) [11]u8 {
    var cpf: [11]u8 = undefined;
    @memcpy(cpf[0..9], &first);
    for (9..11) |len| {
        var sum: usize = 0;
        for (cpf[0..len], 0..) |digit, at| sum += (digit - '0') * (len + 1 - at);
        cpf[len] = @intCast('0' + (sum * 10 % 11) % 10);
    }
    return cpf;
}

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

    const provisioning = @import("infrastructure/persistence/schema/provisioning.zig");
    for (0..3) |at| try provisioning.createUser(gpa, io, owner, .{ .login = people.login(at), .name = "Someone", .password = "pencil" });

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
    // Two legs of an installment alike in account and memo, as a purchase split in two categories pays them.
    try alice.exec("insert into finance.transaction_split (cod_ledger, id_split, cod_transaction, cod_account, num_split, " ++
        "dec_amount, num_installment, dat_installment_due, txt_memo) select t.cod_ledger, gen_random_uuid(), t.id_transaction, " ++
        "(select id_account from finance.account a where a.cod_ledger = t.cod_ledger limit 1), n, 1, 1, current_date, 'Tinta' " ++
        "from finance.transaction t, generate_series(1, 2) n", &.{});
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
    try std.testing.expectEqualStrings("access.invite.no_user", key(try alice.invite(ledger.id, "00000000191", .editor)));
    try std.testing.expect(try alice.invite(ledger.id, people.login(1), .editor) == null);
    try std.testing.expectEqualStrings("access.invite.exists", key(try alice.invite(ledger.id, people.login(1), .reader)));
    const masked = @import("domain/access/access.zig").maskedCpf(people.login(1));
    try std.testing.expectEqualStrings(masked.text(), (try alice.pending(scratch, ledger.id))[0].login);
    try std.testing.expectEqual(@as(usize, 0), (try bob.ledgers(scratch)).len);
    try std.testing.expectEqualStrings("access.denied", key(try bob.rename(scratch, ledger.id, "Minha")));

    const invitation = (try bob.invitations(scratch))[0];
    try std.testing.expectEqualStrings("Casa", invitation.ledger);
    try std.testing.expect(try bob.answer(invitation.id, true) == null);
    try std.testing.expectEqualStrings("access.invitation.gone", key(try bob.answer(invitation.id, true)));
    try std.testing.expectEqual(@as(u32, 2), (try bob.ledgers(scratch))[0].members);
    const seen = try bob.members(scratch, ledger.id);
    try std.testing.expectEqual(@as(usize, 2), seen.len);
    try std.testing.expect(!seen[0].me and seen[1].me);
    try std.testing.expectEqualStrings("access.denied", key(try bob.removeMember(ledger.id, seen[0].user)));
    try std.testing.expectEqualStrings("access.denied", key(try bob.removeLedger(scratch, ledger.id, "Casa")));

    try std.testing.expect(try alice.rename(scratch, ledger.id, "Lar") == null);
    try std.testing.expectEqualStrings("Lar", (try bob.ledgers(scratch))[0].name);
    try std.testing.expect(try alice.removeMember(ledger.id, seen[1].user) == null);
    try std.testing.expectEqual(@as(usize, 0), (try bob.ledgers(scratch)).len);
    try std.testing.expect(try alice.removeLedger(scratch, ledger.id, "Lar") == null);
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
    /// Each change kept is answered as if the server's reply never came.
    lose: bool = false,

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
        if (self.lose) return error.Unreachable;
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

/// The totals by month kept in the database are what the legs of `whole` add up to, and what a screen reads of the ledger
/// makes it show the same as the ledger whole.
fn expectTotals(connection: *persistence.Connection, scratch: std.mem.Allocator, whole: *const @import("domain/ledger/ledger.zig").Ledger) !void {
    const reading = @import("infrastructure/persistence/finance_reading.zig");
    const parts = @import("infrastructure/http/memory_parts.zig");
    var text: [36]u8 = undefined;
    const key_text = @import("domain/shared/id.zig").text(whole.id, &text);
    var every = try reading.part(gpa, scratch, connection, .{ .ledger = whole.id, .key = key_text, .part = .{
        .totals = .{ .first = .{ .year = 1, .month = 1 }, .last = .{ .year = 9999, .month = 12 } },
    } });
    defer every.deinit();
    try std.testing.expectEqual(0, every.ledger.transactions.all().len);
    const legs = try parts.totalsOf(whole, scratch);
    try std.testing.expect(legs.len > 0);
    try std.testing.expectEqual(legs.len, every.ledger.totals.?.len);
    for (legs) |expected| {
        const kept = for (every.ledger.totals.?) |each| {
            if (std.meta.eql(each.account, expected.account) and std.meta.eql(each.month, expected.month)) break each;
        } else return error.NoTotal;
        try std.testing.expectEqual(expected, kept);
    }
    const screens: Screens = .{ .connection = connection, .scratch = scratch, .whole = whole, .key = key_text };
    try screens.reports();
    try screens.installments();
    try screens.budgets();
    try screens.statements();
    try screens.home();
    try screens.chart();
    try screens.projects();
    try screens.drawers();
}

/// Each screen, worked out on what it reads of the ledger and on the ledger whole.
const Screens = struct {
    connection: *persistence.Connection,
    scratch: std.mem.Allocator,
    whole: *const @import("domain/ledger/ledger.zig").Ledger,
    key: []const u8,

    const shared = @import("application/ports/shared_ledger.zig");
    const day: @import("domain/shared/date.zig").Date = .{ .year = 2026, .month = 12, .day = 30 };

    /// The caller closes it.
    fn read(self: Screens, part: shared.Part) !@import("domain/replication/replica.zig").Replica {
        const reading = @import("infrastructure/persistence/finance_reading.zig");
        return reading.part(gpa, self.scratch, self.connection, .{ .ledger = self.whole.id, .key = self.key, .part = part });
    }

    /// Evolução and Patrimônio, and what their values are made of.
    fn reports(self: Screens) !void {
        const overview = @import("application/usecases/overview_use_case.zig");
        const worth = @import("application/usecases/worth_use_case.zig");
        var listed: usize = 0;
        for ([_]u16{ 2025, 2026, 2027 }) |year| {
            const months: shared.Months = .ofYear(year);
            var part = try self.read(.{ .totals = months });
            defer part.deinit();
            for ([_]bool{ false, true }) |planned| {
                const spec: overview.Spec = .{ .year = year, .today = day, .planned = planned, .all = true };
                const expected = try (overview.OverviewUseCase{ .ledger = self.whole }).evolution(self.scratch, spec);
                const found = try (overview.OverviewUseCase{ .ledger = &part.ledger }).evolution(self.scratch, spec);
                try std.testing.expectEqualDeep(expected, found);
            }
            const expected = try (worth.WorthUseCase{ .ledger = self.whole }).netWorth(self.scratch, year, day, "");
            const found = try (worth.WorthUseCase{ .ledger = &part.ledger }).netWorth(self.scratch, year, day, "");
            try std.testing.expectEqualDeep(expected, found);
            for (try self.whole.chart.rootIds(self.scratch)) |root| {
                var detailed = try self.read(.{ .totals = months, .listed = .{ .account = .{ .id = root, .days = months.days() } } });
                defer detailed.deinit();
                for ([_]u8{ 5, 11, 12 }) |column| {
                    const asked: overview.Asked = .{ .year = year, .account = root, .column = column, .planned = true, .all = true };
                    const entries = try (overview.OverviewUseCase{ .ledger = self.whole }).detail(self.scratch, asked, day);
                    try std.testing.expectEqualDeep(entries, try (overview.OverviewUseCase{ .ledger = &detailed.ledger }).detail(self.scratch, asked, day));
                    listed += entries.entries.len;
                    const value: worth.Asked = .{ .year = year, .account = root, .column = column };
                    const memory = try (worth.WorthUseCase{ .ledger = self.whole }).memory(self.scratch, value);
                    try std.testing.expectEqualDeep(memory, try (worth.WorthUseCase{ .ledger = &detailed.ledger }).memory(self.scratch, value));
                    listed += memory.entries.len;
                }
            }
        }
        try std.testing.expect(listed > 0);
    }

    /// Orçamento, which reads no transaction.
    fn budgets(self: Screens) !void {
        const planning = @import("application/usecases/planning_use_case.zig");
        var planned: usize = 0;
        for ([_]u16{ 2025, 2026, 2027 }) |year| {
            var part = try self.read(planning.budgetPart(year));
            defer part.deinit();
            const expected = try (planning.PlanningUseCase{ .ledger = self.whole }).budget(self.scratch, year, "");
            try std.testing.expectEqualDeep(expected, try (planning.PlanningUseCase{ .ledger = &part.ledger }).budget(self.scratch, year, ""));
            try std.testing.expectEqual(0, part.ledger.transactions.all().len);
            planned += @intFromBool(!expected.expense.isZero());
        }
        try std.testing.expect(planned > 0);
    }

    /// Extrato of every account with one, together and with each `Show`, month by month.
    fn statements(self: Screens) !void {
        const screen = @import("application/usecases/entries_use_case.zig");
        const date = @import("domain/shared/date.zig");
        const accounts = try (screen.EntriesUseCase{ .ledger = self.whole }).statementAccounts(self.scratch, null);
        const checked = try self.scratch.alloc(@import("domain/shared/id.zig").Id, accounts.len);
        for (checked, accounts) |*id, account| id.* = account.id;
        var opened: usize = 0;
        for (0..18) |back| {
            const month = date.plus(date.monthOf(day), 3 - @as(i32, @intCast(back)));
            var part = try self.read(screen.statementPart(month));
            defer part.deinit();
            for ([_]?[]const @import("domain/shared/id.zig").Id{ null, checked }) |scope| {
                for ([_]@import("domain/ledger/statement.zig").Show{ .realized, .both, .planned }) |show| {
                    const spec: screen.StatementSpec = .{ .month = month, .show = show, .checked = scope };
                    const expected = try (screen.EntriesUseCase{ .ledger = self.whole }).statement(self.scratch, spec);
                    try std.testing.expectEqualDeep(expected, try (screen.EntriesUseCase{ .ledger = &part.ledger }).statement(self.scratch, spec));
                    opened += @intFromBool(expected.lines.len > 0 and !expected.figures.?.opening.isZero());
                }
            }
        }
        try std.testing.expect(opened > 0);
    }

    /// Início, with each number of months it shows.
    fn home(self: Screens) !void {
        const overview = @import("application/usecases/overview_use_case.zig");
        const date = @import("domain/shared/date.zig");
        var moved: usize = 0;
        for ([_]u16{ 1, 3, 6, 12 }) |span| {
            for ([_]i32{ -5, 0, 2 }) |later| {
                const today = date.addMonths(day, later);
                var part = try self.read(overview.homePart(today, span));
                defer part.deinit();
                const expected = try (overview.OverviewUseCase{ .ledger = self.whole }).home(self.scratch, today, span);
                try std.testing.expectEqualDeep(expected, try (overview.OverviewUseCase{ .ledger = &part.ledger }).home(self.scratch, today, span));
                moved += @intFromBool(!expected.incoming.isZero());
            }
        }
        try std.testing.expect(moved > 0);
    }

    /// Plano de contas, on days in the middle and at the end of a month.
    fn chart(self: Screens) !void {
        const records = @import("application/usecases/records_use_case.zig");
        var held: usize = 0;
        for ([_]@TypeOf(day){ .{ .year = 2026, .month = 6, .day = 30 }, .{ .year = 2026, .month = 11, .day = 12 }, day, .{ .year = 2026, .month = 12, .day = 31 } }) |at| {
            var part = try self.read(records.chartPart(at));
            defer part.deinit();
            const expected = try (records.RecordsUseCase{ .ledger = self.whole }).chart(self.scratch, at, "");
            try std.testing.expectEqualDeep(expected, try (records.RecordsUseCase{ .ledger = &part.ledger }).chart(self.scratch, at, ""));
            held += @intFromBool(!expected.assets.total.isZero());
        }
        try std.testing.expect(held > 0);
    }

    /// Projetos: the list, and each one.
    fn projects(self: Screens) !void {
        const records = @import("application/usecases/records_use_case.zig");
        const whole: records.RecordsUseCase = .{ .ledger = self.whole };
        var all = try self.read(records.projectsPart(null));
        defer all.deinit();
        try std.testing.expectEqualDeep(try whole.projects(self.scratch, ""), try (records.RecordsUseCase{ .ledger = &all.ledger }).projects(self.scratch, ""));
        var entries: usize = 0;
        for (self.whole.projects.projects.keys()) |id| {
            var part = try self.read(records.projectsPart(id));
            defer part.deinit();
            const expected = (try whole.project(self.scratch, id)).?;
            try std.testing.expectEqualDeep(expected, (try (records.RecordsUseCase{ .ledger = &part.ledger }).project(self.scratch, id)).?);
            try std.testing.expectEqual(expected.transactions, part.ledger.transactions.all().len);
            entries += expected.transactions;
        }
        try std.testing.expect(entries > 0);
    }

    /// The drawer of each entry; what reads only the accounts and the month closed.
    fn drawers(self: Screens) !void {
        const drawer = @import("application/usecases/drawer_use_case.zig");
        for (self.whole.transactions.all(), 0..) |transaction, at| {
            if (at % 7 != 0 and !self.whole.projects.touchesArchived(transaction)) continue;
            var part = try self.read(drawer.part(transaction.id));
            defer part.deinit();
            const expected = (try drawer.of(self.scratch, self.whole, transaction.id)).?;
            const found = (try drawer.of(self.scratch, &part.ledger, transaction.id)).?;
            try std.testing.expectEqual(1, part.ledger.transactions.all().len);
            try std.testing.expectEqualDeep(expected.rows, found.rows);
            try std.testing.expectEqualDeep(expected.undoings, found.undoings);
            try std.testing.expectEqualDeep(expected.years, found.years);
            try std.testing.expectEqualDeep(expected.accounts, found.accounts);
            try std.testing.expectEqualDeep(expected.items, found.items);
        }
        const screen = @import("application/usecases/entries_use_case.zig");
        var chart_only = try self.read(.{});
        defer chart_only.deinit();
        const expected = try (screen.EntriesUseCase{ .ledger = self.whole }).choices(self.scratch);
        try std.testing.expectEqualDeep(expected, try (screen.EntriesUseCase{ .ledger = &chart_only.ledger }).choices(self.scratch));
        try std.testing.expectEqual(self.whole.closed, chart_only.ledger.closed);
        try std.testing.expectEqual(0, chart_only.ledger.transactions.all().len);
    }

    /// Parcelamentos, month by month.
    fn installments(self: Screens) !void {
        const screen = @import("application/usecases/entries_use_case.zig");
        const date = @import("domain/shared/date.zig");
        var listed: usize = 0;
        for (0..18) |back| {
            const month = date.plus(date.monthOf(day), 3 - @as(i32, @intCast(back)));
            var part = try self.read(screen.installmentsPart(month));
            defer part.deinit();
            const expected = try (screen.EntriesUseCase{ .ledger = self.whole }).installments(self.scratch, month, "");
            try std.testing.expectEqualDeep(expected, try (screen.EntriesUseCase{ .ledger = &part.ledger }).installments(self.scratch, month, ""));
            try std.testing.expectEqual(expected.purchases.len, part.ledger.transactions.all().len);
            listed += expected.purchases.len;
        }
        try std.testing.expect(listed > 0);
    }
};

/// Three sums of the ledger made wrong, as who changes the database from outside does: one of another value, one missing
/// and one of a month with nothing.
fn spoil(owner: *persistence.Connection, ledger: []const u8) !void {
    try owner.exec("delete from finance.account_month where ctid = (select min(ctid) from finance.account_month where cod_ledger = $1)", &.{ledger});
    try owner.exec("update finance.account_month set dec_incoming = dec_incoming + 1 " ++
        "where ctid = (select min(ctid) from finance.account_month where cod_ledger = $1)", &.{ledger});
    try owner.exec("insert into finance.account_month select cod_ledger, id_account, date '1990-01-01', 5, 0, 0, 0, 0, 5, 5 " ++
        "from finance.account where cod_ledger = $1 limit 1", &.{ledger});
}

/// The recalculation of Administração corrects only what is wrong, as the user of the session and as the server; who only
/// reads the ledger corrects nothing, and a write that read before a correction is a conflict.
fn expectRecounted(
    server: Server,
    owner: *persistence.Connection,
    people: struct { writer: *PostgresAccessDirectory, reader: *PostgresAccessDirectory },
    scratch: std.mem.Allocator,
    whole: *const @import("domain/ledger/ledger.zig").Ledger,
) !void {
    const recounts = @import("infrastructure/persistence/totals_recount.zig");
    var text: [36]u8 = undefined;
    const ledger = @import("domain/shared/id.zig").text(whole.id, &text);
    const version = "select num_version from finance.ledger where id_ledger = $1";
    const before = try count(owner, version, &.{ledger});
    try spoil(owner, ledger);
    var reader: recounts.SessionTotals = .{ .directory = people.reader };
    try std.testing.expectEqual(0, (try reader.keeper().recount(scratch)).ledgers);
    var writer: recounts.SessionTotals = .{ .directory = people.writer };
    const found = try writer.keeper().recount(scratch);
    try std.testing.expectEqual(1, found.ledgers);
    try std.testing.expectEqual(3, found.fixed);
    try expectTotals(owner, scratch, whole);
    try std.testing.expectEqual(0, (try writer.keeper().recount(scratch)).fixed);

    try spoil(owner, ledger);
    var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = server.options };
    var pool = try pg.Pool.init(gpa, io, "totals", pg.poolFactory(&source), .{ .max_size = 1 });
    defer pool.deinit();
    const late = try server.owner();
    defer late.close();
    try late.exec("begin isolation level repeatable read", &.{});
    _ = try count(late, version, &.{ledger});
    var all: recounts.ServerTotals = .{ .pool = &pool };
    const every = try all.keeper().recount(scratch);
    try std.testing.expect(every.ledgers >= 1);
    try std.testing.expectEqual(3, every.fixed);
    try expectTotals(owner, scratch, whole);
    try expectError(error.Postgres, late.exec("update finance.ledger set num_version = num_version + 1 where id_ledger = $1", &.{ledger}));
    try std.testing.expectEqualStrings("40001", late.lastCode());
    try std.testing.expectEqual(before, try count(owner, version, &.{ledger}));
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
    // As the standalone mode: a second session of the same user, which only reads.
    var alice_reader: PostgresAccessDirectory = .{ .gpa = gpa, .io = io, .options = server.options };
    alice_directory.twin = &alice_reader;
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
    const calendars = @import("infrastructure/ui/shell/calendar.zig");
    const today = (calendars.Calendar{ .io = io }).today();
    try @import("infrastructure/ui/shell/sample.zig").fill(&book, scratch, today);
    try expectTotals(owner, scratch, book.ledger());

    const ids = @import("domain/shared/id.zig");
    // From here each change is kept and its answer lost: the ledger read again from the database shows it, and none
    // fails.
    counting.lose = true;
    try std.testing.expect(try book.write(scratch, &.{.{ .rule_saved = .{ .id = ids.random(io), .prefix = "POSTO", .category = try accountNamed(&book, "Combustível") } }}) == null);
    book.renew();
    // A rule needs no category: one never had it, and the other loses it with the account, and keeps what else it has.
    const passing = ids.random(io);
    const under = book.ledger().chart.get(try accountNamed(&book, "Combustível")).parent.?;
    try std.testing.expect(try actions.createAccount(&book, scratch, .{ .id = passing, .name = "Passageira", .parent = under, .type = .expense }) == null);
    book.renew();
    try std.testing.expect(try book.write(scratch, &.{
        .{ .rule_saved = .{ .id = ids.random(io), .prefix = "LOJA", .note = "Conferir" } },
        .{ .rule_saved = .{ .id = ids.random(io), .prefix = "CURSO", .category = passing, .description = "Curso", .note = "Aula" } },
        .{ .rule_saved = .{ .id = ids.random(io), .prefix = "FEIRA", .category = passing } },
    }) == null);
    book.renew();
    try std.testing.expect(try actions.deleteAccount(&book, scratch, .{ .account = passing, .rebase = null }) == null);
    book.renew();
    try std.testing.expect(try actions.deleteTransaction(&book, scratch, try transactionNamed(&book, "Corridas")) == null);
    book.renew();
    const restaurants = try accountNamed(&book, "Restaurantes");
    try std.testing.expect(try actions.deleteAccount(&book, scratch, .{ .account = restaurants, .rebase = try accountNamed(&book, "Supermercado") }) == null);
    book.renew();
    const appliances = try accountNamed(&book, "Eletrodomésticos");
    try std.testing.expectEqualStrings("project.archived", (try actions.deleteAccount(&book, scratch, .{ .account = appliances, .rebase = try accountNamed(&book, "Cursos") })).?.key);
    const date = @import("domain/shared/date.zig");
    try std.testing.expect(try actions.close(&book, scratch, date.plus(date.monthOf(today), -6)) == null);
    book.renew();
    counting.lose = false;
    try std.testing.expectEqual(0, counting.failures);
    // After a transaction and an account were deleted, the legs of the account gone to another.
    try expectTotals(owner, scratch, book.ledger());

    const kept: Print = .of(&book);
    try std.testing.expect(kept.transactions > 50 and kept.budget > 0 and kept.items > 0 and kept.rules == 3 and kept.archived == 1);
    var again = try books.Book.attach(gpa, io, alice_ledger.store(), ledger.id);
    defer again.close();
    try std.testing.expectEqualDeep(kept, Print.of(&again));
    // The second session lists and reads the same, and what it reads is noted in the store that writes.
    const reading: AccessUseCase = .{ .directory = alice_reader.directory() };
    try std.testing.expectEqualStrings("Casa", (try reading.ledgers(scratch))[0].name);
    alice_ledger.writable = false;
    var reader_ledger: FinanceLedger = .{ .directory = &alice_reader, .of = &alice_ledger };
    var apart = try (books.Library{ .gpa = gpa, .io = io, .store = alice_ledger.store(), .reads = reader_ledger.store() }).open(ledger.id);
    defer apart.close();
    try std.testing.expect(alice_ledger.writable);
    try std.testing.expectEqualDeep(kept, Print.of(&apart));
    // The screens read their part over it, in a transaction that ends: read twice, the same as computed on the whole.
    const LocalReportFacade = @import("infrastructure/ui/screens/facade/local/local_report_facade.zig").LocalReportFacade;
    var local: LocalReportFacade = .{ .use_case = .{ .parts = reader_ledger.parts() } };
    const reports = @import("application/usecases/screen_reports_use_case.zig");
    const asked: reports.Request = .{ .statement = .{ .month = date.monthOf(today), .show = .both } };
    const computed = try reports.answer(apart.ledger(), scratch, asked);
    for (0..2) |_| try std.testing.expectEqualDeep(computed, local.facade().read(scratch, ledger.id, .{ .request = asked }).report);
    // What the database gives back is what was written: writing all of it once more would change nothing.
    const confirm = @import("infrastructure/ui/shell/confirm.zig");
    const snapshot = @import("domain/replication/snapshot.zig");
    try std.testing.expect(try confirm.holds(gpa, scratch, &again.replica, try snapshot.state(scratch, &book.replica)));

    // The change of a transaction of the month closed is held; discarded, the transaction stays, there and in the database.
    const stored = for (book.ledger().transactions.all()) |each| {
        if (!each.installed() and each.legs[0].due == null and date.order(each.date, today) == .lt) break each;
    } else return error.NoTransaction;
    try std.testing.expect(try actions.close(&book, scratch, date.monthOf(stored.date)) == null);
    var changed = stored;
    changed.date = today;
    const changes: @import("application/usecases/change_use_case.zig").ChangeUseCase = .{ .book = book.port() };
    try std.testing.expectEqualStrings("ledger.conflict.held", (try changes.retry(scratch, changed)).?.key);
    try std.testing.expect(try changes.discard(scratch, stored.id) == null);
    try std.testing.expect(try actions.close(&book, scratch, kept.closed) == null);
    try std.testing.expectEqual(0, book.replica.held.all().len);
    try std.testing.expectEqualDeep(kept, Print.of(&book));
    var intact = try books.Book.attach(gpa, io, alice_ledger.store(), ledger.id);
    defer intact.close();
    try std.testing.expectEqualDeep(kept, Print.of(&intact));
    try std.testing.expectEqual(stored.date, intact.ledger().transactions.find(stored.id).?.date);

    // A transaction that changes month, account and situation leaves the totals of where it was.
    var moved = stored;
    moved.date = date.addMonths(today, 1);
    const legs = try scratch.dupe(@import("domain/ledger/transaction.zig").Leg, stored.legs);
    for (legs) |*leg| leg.realized = false;
    legs[1].account = try accountNamed(&book, "Cursos");
    moved.legs = legs;
    try std.testing.expect(try book.write(scratch, &.{.{ .transaction_written = moved }}) == null);
    try expectTotals(owner, scratch, book.ledger());
    try std.testing.expect(try book.write(scratch, &.{.{ .transaction_written = stored }}) == null);
    try expectTotals(owner, scratch, book.ledger());
    try expectRecounted(server, owner, .{ .writer = &alice_directory, .reader = &bob_directory }, scratch, book.ledger());

    // A month closed past the year 9999, kept once, does not take the ledger down.
    var id_text: [36]u8 = undefined;
    try owner.exec("update finance.ledger set dat_closed_until = '10000-01-31' where id_ledger = $1", &.{ids.text(ledger.id, &id_text)});
    var far = try books.Book.attach(gpa, io, alice_ledger.store(), ledger.id);
    defer far.close();
    try std.testing.expectEqual(date.YearMonth{ .year = 9999, .month = 12 }, far.ledger().closed.?);
    try std.testing.expect(try actions.close(&far, scratch, kept.closed) == null);

    // Bob reads the same ledger; what he tries to write is refused by the database, said, and undone.
    var text: [36]u8 = undefined;
    var bob_ledger: FinanceLedger = .{ .directory = &bob_directory };
    var seen = try books.Book.attach(gpa, io, bob_ledger.store(), ledger.id);
    defer seen.close();
    try std.testing.expect(!bob_ledger.writable);
    try std.testing.expectEqualDeep(kept, Print.of(&seen));
    try std.testing.expectEqualStrings("ledger.write.denied", (try actions.saveGroup(&seen, scratch, ids.random(io), "Dele")).?.key);
    seen.renew();
    try std.testing.expectEqualDeep(kept, Print.of(&seen));
    bob_ledger.writable = true;
    try std.testing.expectEqualStrings("ledger.write.denied", (try actions.saveGroup(&seen, scratch, ids.random(io), "Dele")).?.key);
    seen.renew();
    try std.testing.expectEqualDeep(kept, Print.of(&seen));

    // Each change moved the version up, so that a client of the server that read it before reads it again.
    try std.testing.expect(try count(owner, "select num_version from finance.ledger where id_ledger = $1", &.{ids.text(ledger.id, &text)}) > 50);

    // A ledger with all that in it goes whole when its owner removes it.
    try std.testing.expect(try alice.removeLedger(scratch, ledger.id, "Casa") == null);
    try std.testing.expectEqual(0, try count(owner, "select count(*) from finance.account where cod_ledger = $1", &.{ids.text(ledger.id, &text)}));
    try std.testing.expectEqual(0, try count(owner, "select count(*) from finance.account_month where cod_ledger = $1", &.{ids.text(ledger.id, &text)}));

    // Sair closes both sessions.
    alice.signOut();
    try std.testing.expect(alice_directory.session == null and alice_reader.session == null);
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

fn dropJava(owner: *persistence.Connection) void {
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

    // The import writes its legs by itself: the totals by month are taken with it.
    const totals = "select count(*) from finance.account_month where dat_month = '2026-02-01' and ";
    try std.testing.expectEqual(1, try count(owner, totals ++ "dec_incoming = 0 and dec_outgoing = 120.50 and dec_balance = -120.50", &.{}));
    try std.testing.expectEqual(1, try count(owner, totals ++ "dec_incoming = 120.50 and dec_outgoing = 0 and dec_balance = 120.50", &.{}));
    try std.testing.expectEqual(0, try count(owner, "select count(*) from public.account where txt_name = 'Banco' and num_sequence <> 6", &.{}));
}

const Api = @import("infrastructure/http/api.zig").Api;
const wire = @import("infrastructure/http/wire/access_wire.zig");
const guards = @import("infrastructure/http/server/guard.zig");

/// A status the server answered, through the routes and the guard.
fn answered(expected: @import("commons/protocol/http.zig").Status, response: anytype) !void {
    const got = try response;
    if (got.status != expected) std.debug.print("{t} != {t}: {s}\n", .{ expected, got.status, got.body.bytes });
    try std.testing.expectEqual(expected, got.status);
}

/// The token of `login`, signed in through the API.
fn session(api: *Api, login: []const u8) ![]const u8 {
    const body = try api.encoded(wire.Credentials{ .login = login, .password = "pencil12" });
    const response = try api.call(.post, guards.prefix ++ "/sessions", null, body);
    try std.testing.expectEqual(.created, response.status);
    return (try api.decoded(wire.Session, response)).token;
}

test "the server keeps each user to its own ledgers, over one shared pool logged in as the owner" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    const owner = try server.owner();
    defer owner.close();
    _ = try migrator.migrate(gpa, owner);
    const people: People = try .init();
    defer people.drop(owner);

    var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = server.options };
    var pool = try pg.Pool.init(gpa, io, "test", pg.poolFactory(&source), .{});
    defer pool.deinit();
    var postgres: backends.Postgres = .{ .gpa = gpa, .io = io, .pool = &pool };
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    api.use(postgres.backend());
    const p = guards.prefix;

    for (0..2) |at| {
        const code = try codeFor(owner, people.login(at));
        const user = wire.NewUser{ .login = people.login(at), .name = "Someone", .password = "pencil12", .repeat = "pencil12", .code = code };
        try answered(.created, api.call(.post, p ++ "/users", null, try api.encoded(user)));
    }
    // A code is good for its CPF, until its time, once: a user that is not made leaves it good.
    var third: wire.NewUser = .{ .login = people.login(2), .name = "Carol", .password = "pencil12", .repeat = "pencil12" };
    third.code = "AAAA-AAAA";
    try answered(.conflict, api.call(.post, p ++ "/users", null, try api.encoded(third)));
    third.code = try codeFor(owner, people.login(2));
    try owner.exec("update app.signup_code set tms_expires = now() - interval '1 second' where txt_cpf = $1", &.{people.login(2)});
    try answered(.conflict, api.call(.post, p ++ "/users", null, try api.encoded(third)));
    _ = try codeFor(owner, people.login(0));
    third.login = people.login(0);
    try answered(.conflict, api.call(.post, p ++ "/users", null, try api.encoded(third)));
    try std.testing.expectEqual(@as(i64, 1), try count(owner, "select count(*) from app.signup_code where txt_cpf = $1", &.{people.login(0)}));
    var stored: [hash_text]u8 = undefined;
    const hash = try single(owner, "select txt_password from app.app_user where txt_cpf = $1", &.{people.login(0)}, &stored);
    try std.testing.expect(std.mem.startsWith(u8, hash, "$argon2id$") and std.mem.find(u8, hash, "pencil12") == null);
    const wrong = try api.encoded(wire.Credentials{ .login = people.login(0), .password = "wrong123" });
    try answered(.unauthorized, api.call(.post, p ++ "/sessions", null, wrong));
    const alice = try session(&api, people.login(0));
    const bob = try session(&api, people.login(1));

    // The preferences are of who asks: each its own, the last one kept in place of the one before.
    for ([_][]const u8{ "dark", "light" }) |theme| {
        const sent = [_]wire.Setting{ .{ .name = "THEME", .value = theme }, .{ .name = "FONT_SIDE", .value = "16" } };
        try answered(.ok, api.call(.post, p ++ "/settings", alice, try api.encoded(wire.Settings{ .settings = &sent })));
    }
    const preferred = (try api.decoded(wire.Settings, try api.call(.get, p ++ "/settings", alice, ""))).settings;
    try std.testing.expectEqual(2, preferred.len);
    try std.testing.expectEqualStrings("16", preferred[0].value);
    try std.testing.expectEqualStrings("light", preferred[1].value);
    try std.testing.expectEqual(0, (try api.decoded(wire.Settings, try api.call(.get, p ++ "/settings", bob, ""))).settings.len);

    // The initial administrator: the password of the configuration when the server starts; none, it is blocked.
    const directory = @import("infrastructure/persistence/server_access_directory.zig");
    const admin_login = @import("domain/access/access.zig").initial_admin_cpf;
    const first = try api.encoded(wire.Credentials{ .login = "000.000.000-00", .password = "first-secret" });
    defer owner.exec("delete from app.app_user where txt_cpf = $1", &.{admin_login}) catch {};
    try directory.keepInitialAdmin(gpa, io, owner, "");
    try answered(.unauthorized, api.call(.post, p ++ "/sessions", null, first));
    try directory.keepInitialAdmin(gpa, io, owner, "first-secret");
    const opened = try api.call(.post, p ++ "/sessions", null, first);
    try std.testing.expect((try api.decoded(wire.Session, opened)).admin);
    try directory.keepInitialAdmin(gpa, io, owner, "second-secret");
    try answered(.unauthorized, api.call(.post, p ++ "/sessions", null, first));
    try directory.keepInitialAdmin(gpa, io, owner, "");
    const second = try api.encoded(wire.Credentials{ .login = admin_login, .password = "second-secret" });
    try answered(.unauthorized, api.call(.post, p ++ "/sessions", null, second));

    // The pause between reloads an administrator keeps, over the one there was; none kept, the file says it.
    const drop_pause = "delete from app.server_setting where txt_name = 'reload_pause_s'";
    try owner.exec(drop_pause, &.{});
    defer owner.exec(drop_pause, &.{}) catch {};
    try std.testing.expectEqual(@as(?u32, null), try directory.reloadPause(owner));
    for ([_][]const u8{ "9", "12" }) |seconds| {
        const unit = try postgres.backend().begin(api.allocator(), null);
        const keeper: AccessUseCase = .{ .directory = unit.directory };
        try std.testing.expectEqual(try std.fmt.parseInt(u32, seconds, 10), (try keeper.keepReloadPause(seconds)).done);
        try unit.finish(true);
    }
    try std.testing.expectEqual(@as(?u32, 12), try directory.reloadPause(owner));

    try answered(.created, api.call(.post, p ++ "/ledgers", alice, try api.encoded(wire.Name{ .name = "Casa" })));
    const ledger = (try api.decoded(wire.Ledgers, try api.call(.get, p ++ "/ledgers", alice, ""))).items[0];
    try std.testing.expectEqual(wire.Role.owner, ledger.role);
    const members = try api.route("/ledgers/{s}/members", ledger.id);
    const invitations = try api.route("/ledgers/{s}/invitations", ledger.id);
    const one = try api.route("/ledgers/{s}", ledger.id);
    try answered(.not_found, api.call(.get, members, bob, ""));
    try answered(.not_found, api.call(.patch, one, bob, try api.encoded(wire.Name{ .name = "Minha" })));
    try std.testing.expectEqual(@as(usize, 0), (try api.decoded(wire.Ledgers, try api.call(.get, p ++ "/ledgers", bob, ""))).items.len);

    const invite = wire.Invite{ .login = people.login(1), .role = .editor };
    try answered(.created, api.call(.post, invitations, alice, try api.encoded(invite)));
    try answered(.conflict, api.call(.post, invitations, alice, try api.encoded(invite)));
    const invitation = (try api.decoded(wire.Invitations, try api.call(.get, p ++ "/invitations", bob, ""))).items[0];
    try std.testing.expectEqualStrings("Casa", invitation.ledger);
    const reply = try api.route("/invitations/{s}", invitation.id);
    try answered(.no_content, api.call(.post, reply, bob, try api.encoded(wire.Answer{ .accept = true })));
    const seen = (try api.decoded(wire.Members, try api.call(.get, members, bob, ""))).items;
    try std.testing.expectEqual(@as(usize, 2), seen.len);
    try answered(.no_content, api.call(.patch, one, bob, try api.encoded(wire.Name{ .name = "Lar" })));
    try answered(.forbidden, api.call(.get, invitations, bob, ""));
    try answered(.forbidden, api.call(.delete, one, bob, try api.encoded(wire.Removal{ .name = "Lar", .typed = "Lar" })));
    var text: [36]u8 = undefined;
    const alice_out = try std.fmt.allocPrint(api.allocator(), "{s}/{s}", .{ members, @import("domain/shared/id.zig").text(seen[0].user, &text) });
    try answered(.conflict, api.call(.delete, alice_out, bob, ""));

    const bob_out = try std.fmt.allocPrint(api.allocator(), "{s}/{s}", .{ members, @import("domain/shared/id.zig").text(seen[1].user, &text) });
    try answered(.no_content, api.call(.delete, bob_out, alice, ""));
    try answered(.not_found, api.call(.get, members, bob, ""));
    try answered(.no_content, api.call(.delete, one, alice, try api.encoded(wire.Removal{ .name = "Lar", .typed = "Lar" })));
    try std.testing.expectEqual(@as(usize, 0), (try api.decoded(wire.Ledgers, try api.call(.get, p ++ "/ledgers", alice, ""))).items.len);
    try answered(.no_content, api.call(.delete, p ++ "/sessions", alice, ""));
    try answered(.unauthorized, api.call(.get, p ++ "/ledgers", alice, ""));
}

test "a user of the standalone signs in on the server: with its hash, or the first time as its role" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    const owner = try server.owner();
    defer owner.close();
    _ = try migrator.migrate(gpa, owner);
    const people: People = try .init();
    defer people.drop(owner);

    const provisioning = @import("infrastructure/persistence/schema/provisioning.zig");
    for (0..2) |at| {
        try provisioning.createUser(gpa, io, owner, .{ .login = people.login(at), .name = "Someone", .password = "pencil12" });
    }
    // Bob was made before the standalone kept the hash.
    const directory = @import("infrastructure/persistence/server_access_directory.zig");
    try owner.exec(directory.sql.block_user, &.{people.login(1)});

    var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = server.options };
    var pool = try pg.Pool.init(gpa, io, "test", pg.poolFactory(&source), .{});
    defer pool.deinit();
    var postgres: backends.Postgres = .{ .gpa = gpa, .io = io, .pool = &pool };
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    api.use(postgres.backend());
    const entry = guards.prefix ++ "/sessions";
    _ = try session(&api, people.login(0));

    const bob = try api.encoded(wire.Credentials{ .login = people.login(1), .password = "pencil12" });
    const wrong = try api.encoded(wire.Credentials{ .login = people.login(1), .password = "wrong123" });
    const kept = "select count(txt_password) from app.app_user where txt_cpf = $1";
    try answered(.unauthorized, api.call(.post, entry, null, bob));
    postgres.roles = server.options;
    try answered(.unauthorized, api.call(.post, entry, null, wrong));
    try std.testing.expectEqual(0, try count(owner, kept, &.{people.login(1)}));
    // Two wrong passwords in a row make the CPF wait here.
    api.open.succeeded(people.login(1));
    _ = try session(&api, people.login(1));
    try std.testing.expectEqual(1, try count(owner, kept, &.{people.login(1)}));

    // From then on the hash is enough.
    postgres.roles = null;
    try answered(.unauthorized, api.call(.post, entry, null, wrong));
    _ = try session(&api, people.login(1));
}

/// Keeps the code of the CPF, as an administrator would, and gives what Criar usuário types.
fn codeFor(owner: *persistence.Connection, login: []const u8) ![]const u8 {
    const signup_code = @import("domain/access/signup_code.zig");
    const directory = @import("infrastructure/persistence/server_access_directory.zig");
    const hash = signup_code.hash("K7QM4XPD".*);
    try owner.exec(directory.sql.keep_code, &.{ login, &hash, "3600" });
    return "K7QM-4XPD";
}

/// Room for an argon2id hash in text.
const hash_text = 128;

const backends = @import("infrastructure/http/server/backend.zig");
const Id = @import("domain/shared/id.zig").Id;

/// The backend of the server, counted: transactions begun and finished, queries of the guard, and the most connections
/// lent at once (seen as each transaction ends, when it still holds its own).
const Metered = struct {
    inner: backends.Backend,
    pool: *pg.Pool,
    begun: std.atomic.Value(u32) = .init(0),
    finished: std.atomic.Value(u32) = .init(0),
    roles: std.atomic.Value(u32) = .init(0),
    max_lent: std.atomic.Value(u32) = .init(0),

    const Wrapped = struct { metered: *Metered, unit: backends.Unit };

    fn backend(self: *Metered) backends.Backend {
        return .{ .context = self, .begin_fn = begin, .role_fn = role };
    }

    fn begin(context: *anyopaque, arena: std.mem.Allocator, actor: ?@import("domain/access/access.zig").Actor) anyerror!backends.Unit {
        const self: *Metered = @ptrCast(@alignCast(context));
        const unit = try self.inner.begin(arena, actor);
        errdefer unit.abandon();
        _ = self.begun.fetchAdd(1, .monotonic);
        const wrapped = try arena.create(Wrapped);
        wrapped.* = .{ .metered = self, .unit = unit };
        return .{ .directory = unit.directory, .ledger = unit.ledger, .context = wrapped, .finish_fn = finish, .signed_fn = signed };
    }

    fn finish(context: *anyopaque, commit: bool) anyerror!void {
        const wrapped: *Wrapped = @ptrCast(@alignCast(context));
        wrapped.metered.sample();
        // A commit that fails is abandoned after: counted then, once.
        try wrapped.unit.finish(commit);
        _ = wrapped.metered.finished.fetchAdd(1, .monotonic);
    }

    fn signed(context: *anyopaque) ?Id {
        const wrapped: *Wrapped = @ptrCast(@alignCast(context));
        return wrapped.unit.signed();
    }

    fn role(context: *anyopaque, user: Id, ledger: Id) anyerror!?@import("domain/access/access.zig").Role {
        const self: *Metered = @ptrCast(@alignCast(context));
        _ = self.roles.fetchAdd(1, .monotonic);
        return self.inner.roleOf(user, ledger);
    }

    fn sample(self: *Metered) void {
        _ = self.max_lent.fetchMax(self.pool.size() -| self.pool.idleCount(), .monotonic);
    }
};

/// One user of the stress test: its login, which is also the name of its one ledger, and what the API gave it.
const Tenant = struct {
    login: []const u8,
    token: [64]u8 = undefined,
    ledger: Id = undefined,
};

const Phase = enum { sign_up, sign_in, ledger, rounds, writers };

/// Many users at once over few connections: what each sees and writes, counted.
const Stress = struct {
    api: *Api,
    tenants: []Tenant,
    threads: usize,
    rounds: usize,
    phase: Phase = .sign_up,
    requests: std.atomic.Value(u32) = .init(0),
    /// A user that saw or changed what is not its own: must stay 0.
    breaches: std.atomic.Value(u32) = .init(0),
    /// Any other answer than the one expected (a timeout of the pool is a 500).
    failures: std.atomic.Value(u32) = .init(0),
    /// Changes each user keeps in the ledger of the first one, all at once.
    writes: usize = 5,
    /// Changes kept, and those refused because another was kept first (each read again and sent again).
    kept: std.atomic.Value(u32) = .init(0),
    conflicts: std.atomic.Value(u32) = .init(0),

    /// Runs `phase` on every thread; its time in milliseconds.
    fn run(self: *Stress, phase: Phase) !i64 {
        self.phase = phase;
        const sessions = @import("infrastructure/http/server/sessions.zig");
        const start = sessions.nowMs(io);
        var workers: [64]std.Thread = undefined;
        for (workers[0..self.threads], 0..) |*worker, at| worker.* = try std.Thread.spawn(.{}, work, .{ self, at });
        for (workers[0..self.threads]) |worker| worker.join();
        return sessions.nowMs(io) - start;
    }

    fn work(self: *Stress, at: usize) void {
        var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        defer arena.deinit();
        var index = at;
        while (index < self.tenants.len) : (index += self.threads) {
            const rounds = if (self.phase == .rounds) self.rounds else 1;
            for (0..rounds) |_| {
                self.step(arena.allocator(), index) catch {
                    _ = self.failures.fetchAdd(1, .monotonic);
                };
                _ = arena.reset(.retain_capacity);
            }
        }
    }

    fn step(self: *Stress, arena: std.mem.Allocator, index: usize) !void {
        const me = &self.tenants[index];
        const p = guards.prefix;
        switch (self.phase) {
            .sign_up => {
                const user = wire.NewUser{ .login = me.login, .name = me.login, .password = "pencil12", .repeat = "pencil12", .code = "K7QM-4XPD" };
                try self.expect(.created, try self.call(arena, .post, p ++ "/users", null, user));
            },
            .sign_in => {
                const response = try self.call(arena, .post, p ++ "/sessions", null, wire.Credentials{ .login = me.login, .password = "pencil12" });
                try self.expect(.created, response);
                const token = (try decode(wire.Session, arena, response)).token;
                if (token.len != me.token.len) return error.BadToken;
                @memcpy(&me.token, token);
            },
            .ledger => {
                try self.expect(.created, try self.call(arena, .post, p ++ "/ledgers", &me.token, wire.Name{ .name = me.login }));
                const mine = try decode(wire.Ledgers, arena, try self.call(arena, .get, p ++ "/ledgers", &me.token, null));
                if (mine.items.len != 1 or !std.mem.eql(u8, mine.items[0].name, me.login)) return self.breach();
                me.ledger = mine.items[0].id;
            },
            .rounds => try self.round(arena, me, &self.tenants[(index + 1) % self.tenants.len]),
            .writers => try self.write(arena, me),
        }
    }

    /// `writes` changes of `me` in the ledger of the first user, each read and sent again until it is kept.
    fn write(self: *Stress, arena: std.mem.Allocator, me: *const Tenant) !void {
        const lw = @import("infrastructure/http/wire/ledger_wire.zig");
        const ledger = self.tenants[0].ledger;
        for (0..self.writes) |written| {
            var tries: usize = 0;
            while (true) : (tries += 1) {
                if (tries == 500) return error.Starved;
                const now = try decode(lw.State, arena, try self.call(arena, .get, try path(arena, "/state", ledger), &me.token, null));
                var id: Id = undefined;
                io.random(&id);
                const name = try std.fmt.allocPrint(arena, "{s}-{d}", .{ me.login, written });
                const change = lw.Change{ .version = now.version, .payloads = &.{.{ .change = .{ .group_saved = .{ .id = id, .name = name } } }} };
                const response = try self.call(arena, .post, try path(arena, "/changes", ledger), &me.token, change);
                if (response.status == .ok) break;
                if (response.status != .conflict) return error.UnexpectedStatus;
                _ = self.conflicts.fetchAdd(1, .monotonic);
            }
            _ = self.kept.fetchAdd(1, .monotonic);
        }
    }

    /// Reads and writes of `me`, and tries on the ledger of `other`, which must look as if it did not exist.
    fn round(self: *Stress, arena: std.mem.Allocator, me: *const Tenant, other: *const Tenant) !void {
        const p = guards.prefix;
        const mine = try decode(wire.Ledgers, arena, try self.call(arena, .get, p ++ "/ledgers", &me.token, null));
        if (mine.items.len != 1 or !std.mem.eql(u8, &mine.items[0].id, &me.ledger) or !std.mem.eql(u8, mine.items[0].name, me.login)) {
            return self.breach();
        }
        const members = try decode(wire.Members, arena, try self.call(arena, .get, try path(arena, "/members", me.ledger), &me.token, null));
        const shown = @import("domain/access/access.zig").shownCpf(me.login);
        if (members.items.len != 1 or !members.items[0].me or !std.mem.eql(u8, members.items[0].login, shown.text())) return self.breach();
        const theirs = try self.call(arena, .get, try path(arena, "/members", other.ledger), &me.token, null);
        if (theirs.status != .not_found) return self.breach();
        const renamed = try self.call(arena, .patch, try path(arena, "", other.ledger), &me.token, wire.Name{ .name = me.login });
        if (renamed.status != .not_found) return self.breach();
        try self.expect(.no_content, try self.call(arena, .patch, try path(arena, "", me.ledger), &me.token, wire.Name{ .name = me.login }));
    }

    // parameters: 6
    fn call(self: *Stress, arena: std.mem.Allocator, method: @import("commons/protocol/http.zig").Method, to: []const u8, token: ?*const [64]u8, body: anytype) !@import("commons/protocol/http.zig").Response {
        _ = self.requests.fetchAdd(1, .monotonic);
        const bytes = if (@TypeOf(body) == @TypeOf(null)) "" else try @import("infrastructure/http/api.zig").encode(arena, body);
        return self.api.callIn(arena, method, to, if (token) |given| given else null, bytes);
    }

    fn expect(_: *Stress, status: @import("commons/protocol/http.zig").Status, response: anytype) !void {
        if (response.status != status) return error.UnexpectedStatus;
    }

    fn breach(self: *Stress) void {
        _ = self.breaches.fetchAdd(1, .monotonic);
    }
};

const decode = @import("infrastructure/http/api.zig").decode;

/// `/api/v1/ledgers/{ledger}` and `rest`.
fn path(arena: std.mem.Allocator, rest: []const u8, ledger: Id) ![]const u8 {
    var text: [36]u8 = undefined;
    return std.fmt.allocPrint(arena, "{s}/ledgers/{s}{s}", .{ guards.prefix, @import("domain/shared/id.zig").text(ledger, &text), rest });
}

test "stress: many users at once over a pool of few connections, none seeing what is another's, none left lent" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    const server: Server = try .init(scratch);
    const owner = try server.owner();
    defer owner.close();
    _ = try migrator.migrate(gpa, owner);

    const users = 32;
    const threads = 16;
    const connections = 2;
    // The CPFs of the run share their first six digits, random; the next three count the users.
    var prefix: [6]u8 = undefined;
    io.random(&prefix);
    for (&prefix) |*digit| digit.* = '0' + digit.* % 10;
    const like = try std.fmt.allocPrint(scratch, "{s}%", .{&prefix});
    defer {
        const theirs = "(select cod_ledger from finance.ledger_member m join app.app_user u on u.id_user = m.cod_user " ++
            "where u.txt_cpf like $1)";
        owner.exec("delete from finance.transaction_split where cod_ledger in " ++ theirs, &.{like}) catch {};
        owner.exec("delete from finance.ledger where id_ledger in " ++ theirs, &.{like}) catch {};
        owner.exec("delete from app.app_user where txt_cpf like $1", &.{like}) catch {};
    }
    const tenants = try scratch.alloc(Tenant, users);
    for (tenants, 0..) |*tenant, at| {
        var first: [9]u8 = undefined;
        _ = try std.fmt.bufPrint(&first, "{s}{d:0>3}", .{ &prefix, at });
        tenant.* = .{ .login = try scratch.dupe(u8, &cpfOf(first)) };
    }

    var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = server.options };
    var pool = try pg.Pool.init(gpa, io, "stress", pg.poolFactory(&source), .{ .max_size = connections, .acquire_timeout_ms = 120_000 });
    defer pool.deinit();
    var gate = try backends.Postgres.gateFor(gpa, io, 8);
    defer gate.deinit();
    var postgres: backends.Postgres = .{ .gpa = gpa, .io = io, .pool = &pool, .gate = &gate };
    var metered: Metered = .{ .inner = postgres.backend(), .pool = &pool };
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    api.use(metered.backend());

    var stress: Stress = .{ .api = &api, .tenants = tenants, .threads = threads, .rounds = 20 };
    var times: [5]i64 = undefined;
    for (tenants) |tenant| _ = try codeFor(owner, tenant.login);
    for ([_]Phase{ .sign_up, .sign_in, .ledger, .rounds }, times[0..4]) |phase, *time| time.* = try stress.run(phase);
    // Everyone writes in the ledger of the first one, as editor.
    var first: [36]u8 = undefined;
    const shared = @import("domain/shared/id.zig").text(tenants[0].ledger, &first);
    try owner.exec("insert into finance.ledger_member (cod_ledger, cod_user, txt_role) select $1, id_user, 'EDITOR' " ++
        "from app.app_user where txt_cpf like $2 and txt_cpf <> $3", &.{ shared, like, tenants[0].login });
    times[4] = try stress.run(.writers);

    const requests = stress.requests.load(.monotonic);
    const total = times[0] + times[1] + times[2] + times[3] + times[4];
    std.debug.print(
        \\
        \\stress of the pool: {d} users, {d} threads, {d} connections at most
        \\  sign up {d} ms, sign in {d} ms, ledgers {d} ms, {d} rounds {d} ms
        \\  one shared ledger: {d} changes kept in {d} ms, {d} refused as made on an old version and sent again
        \\  {d} requests in {d} ms ({d} per second); {d} transactions, {d} queries of the guard
        \\  connections: {d} lent at most, {d} open at the end, {d} idle; breaches {d}, failures {d}
        \\
    , .{
        users,                                          threads,                       connections,
        times[0],                                       times[1],                      times[2],
        stress.rounds,                                  times[3],                      stress.kept.load(.monotonic),
        times[4],                                       stress.conflicts.load(.monotonic), requests,
        total,                                          @divTrunc(@as(i64, requests) * 1000, @max(total, 1)), metered.begun.load(.monotonic),
        metered.roles.load(.monotonic),                 metered.max_lent.load(.monotonic), pool.size(),
        pool.idleCount(),                               stress.breaches.load(.monotonic), stress.failures.load(.monotonic),
    });

    try std.testing.expectEqual(@as(u32, 0), stress.breaches.load(.monotonic));
    try std.testing.expectEqual(@as(u32, 0), stress.failures.load(.monotonic));
    try std.testing.expectEqual(metered.begun.load(.monotonic), metered.finished.load(.monotonic));
    try std.testing.expect(pool.size() <= connections and metered.max_lent.load(.monotonic) <= connections);
    try std.testing.expectEqual(pool.size(), pool.idleCount());
    const kept = "select count(*) from finance.ledger l join finance.ledger_member m on m.cod_ledger = l.id_ledger " ++
        "join app.app_user u on u.id_user = m.cod_user where u.txt_cpf like $1 and l.txt_name = u.txt_cpf";
    try std.testing.expectEqual(@as(i64, users), try count(owner, kept, &.{like}));
    try std.testing.expectEqual(@as(i64, 2 * users - 1), try count(owner, "select count(*) from finance.ledger_member m " ++
        "join app.app_user u on u.id_user = m.cod_user where u.txt_cpf like $1", &.{like}));
    // No change was lost: every one kept is there, and the version counts them.
    const changes: i64 = @intCast(users * stress.writes);
    try std.testing.expectEqual(changes, @as(i64, stress.kept.load(.monotonic)));
    try std.testing.expectEqual(changes, try count(owner, "select num_version from finance.ledger where id_ledger = $1", &.{shared}));
    try std.testing.expectEqual(changes, try count(owner, "select count(*) from finance.project_group where cod_ledger = $1", &.{shared}));
}

test "a ledger over the server: read with its version, one change per version, and never into another ledger" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    const owner = try server.owner();
    defer owner.close();
    _ = try migrator.migrate(gpa, owner);
    const people: People = try .init();
    defer people.drop(owner);

    var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = server.options };
    var pool = try pg.Pool.init(gpa, io, "test", pg.poolFactory(&source), .{ .max_size = 2 });
    defer pool.deinit();
    var postgres: backends.Postgres = .{ .gpa = gpa, .io = io, .pool = &pool };
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    api.use(postgres.backend());
    const p = guards.prefix;
    const lw = @import("infrastructure/http/wire/ledger_wire.zig");

    var ledgers: [2]Id = undefined;
    var tokens: [2][]const u8 = undefined;
    for (&ledgers, &tokens, 0..) |*ledger, *token, at| {
        const code = try codeFor(owner, people.login(at));
        const user = wire.NewUser{ .login = people.login(at), .name = "Someone", .password = "pencil12", .repeat = "pencil12", .code = code };
        try answered(.created, api.call(.post, p ++ "/users", null, try api.encoded(user)));
        token.* = try session(&api, people.login(at));
        try answered(.created, api.call(.post, p ++ "/ledgers", token.*, try api.encoded(wire.Name{ .name = "Casa" })));
        ledger.* = (try api.decoded(wire.Ledgers, try api.call(.get, p ++ "/ledgers", token.*, ""))).items[0].id;
    }
    const alice = tokens[0];
    const bob = tokens[1];
    const state = try api.route("/ledgers/{s}/state", ledgers[0]);
    const changes = try api.route("/ledgers/{s}/changes", ledgers[0]);

    const read = try api.decoded(lw.State, try api.call(.get, state, alice, ""));
    try std.testing.expectEqual(@as(u64, 0), read.version);
    try std.testing.expect(read.payloads.len >= 6);
    const group: Id = @splat(0x47);
    const saved = lw.Change{ .version = 0, .payloads = &.{.{ .change = .{ .group_saved = .{ .id = group, .name = "Reforma" } } }} };
    try std.testing.expectEqual(@as(u64, 1), (try api.decoded(lw.Kept, try api.call(.post, changes, alice, try api.encoded(saved)))).version);
    try answered(.conflict, api.call(.post, changes, alice, try api.encoded(saved)));
    // What breaks the rules of the domain is refused by the server, and nothing of the change is kept.
    const nameless = lw.Change{ .version = 1, .payloads = &.{
        .{ .change = .{ .group_saved = .{ .id = @splat(0x48), .name = "Viagem" } } },
        .{ .change = .{ .group_saved = .{ .id = @splat(0x49), .name = " " } } },
    } };
    const refusal = try api.call(.post, changes, alice, try api.encoded(nameless));
    try std.testing.expectEqual(.unprocessable_content, refusal.status);
    try std.testing.expectEqualStrings("project.group.name.required", (try api.decoded(wire.Refused, refusal)).key);
    try std.testing.expectEqual(@as(u64, 1), (try api.decoded(lw.State, try api.call(.get, state, alice, ""))).version);
    try answered(.not_found, api.call(.get, state, bob, ""));
    try answered(.not_found, api.call(.post, changes, bob, try api.encoded(saved)));

    // Bob sends, in his own ledger, the id of the group of Alice: hers stays as it was, his gets nothing.
    const stolen = lw.Change{ .version = 0, .payloads = &.{.{ .change = .{ .group_saved = .{ .id = group, .name = "Invadido" } } }} };
    try answered(.ok, api.call(.post, try api.route("/ledgers/{s}/changes", ledgers[1]), bob, try api.encoded(stolen)));
    var name: [32]u8 = undefined;
    var text: [36]u8 = undefined;
    const theirs = @import("domain/shared/id.zig").text(group, &text);
    try std.testing.expectEqualStrings("Reforma", try single(owner, "select txt_name from finance.project_group where id_group = $1", &.{theirs}, &name));
    var in: [36]u8 = undefined;
    try std.testing.expectEqual(@as(i64, 0), try count(owner, "select count(*) from finance.project_group where cod_ledger = $1", &.{
        @import("domain/shared/id.zig").text(ledgers[1], &in),
    }));
}

test "a commit the database did not do is an error, and its connection is not lent again" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    const owner = try server.owner();
    defer owner.close();
    _ = try migrator.migrate(gpa, owner);
    var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = server.options };
    var pool = try pg.Pool.init(gpa, io, "test", pg.poolFactory(&source), .{ .max_size = 1 });
    defer pool.deinit();
    var postgres: backends.Postgres = .{ .gpa = gpa, .io = io, .pool = &pool };
    const user: @import("domain/access/access.zig").Actor = .{ .user = @splat(7) };

    // The server ends the session before the commit.
    const cut = try postgres.backend().begin(arena.allocator(), user);
    _ = try cut.directory.ledgers(arena.allocator());
    try owner.exec("select pg_terminate_backend(pid, 5000) from pg_stat_activity where usename = current_user " ++
        "and state = 'idle in transaction' and pid <> pg_backend_pid()", &.{});
    try std.testing.expect(std.meta.isError(cut.finish(true)));
    try std.testing.expectEqual(0, pool.size());

    // A statement failed and the request went on: the server would answer the commit with a silent rollback.
    const failed = try postgres.backend().begin(arena.allocator(), user);
    try expectError(error.Postgres, failed.directory.createLedger("Casa"));
    try expectError(error.TransactionFailed, failed.finish(true));
    try std.testing.expectEqual(1, pool.idleCount());

    // Finished already: nothing left to do, and the connection still serves.
    failed.abandon();
    const next = try postgres.backend().begin(arena.allocator(), user);
    try std.testing.expectEqual(0, (try next.directory.ledgers(arena.allocator())).len);
    try next.finish(true);
}

test "a request reads the ledger at one instant, and loses to a change kept since" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    const server: Server = try .init(scratch);
    const owner = try server.owner();
    defer owner.close();
    _ = try migrator.migrate(gpa, owner);
    const people: People = try .init();
    defer people.drop(owner);
    var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = server.options };
    var pool = try pg.Pool.init(gpa, io, "test", pg.poolFactory(&source), .{ .max_size = 2 });
    defer pool.deinit();
    var postgres: backends.Postgres = .{ .gpa = gpa, .io = io, .pool = &pool };
    const backend = postgres.backend();

    try owner.exec("insert into app.app_user (txt_cpf, txt_name) values ($1, 'Someone')", &.{people.login(0)});
    const ids = @import("domain/shared/id.zig");
    var text: [36]u8 = undefined;
    const user = ids.parse(try single(owner, "select id_user from app.app_user where txt_cpf = $1", &.{people.login(0)}, &text)).?;
    const making = try backend.begin(scratch, .{ .user = user });
    const ledger = try making.directory.createLedger("Casa");
    try making.finish(true);
    const actor: @import("domain/access/access.zig").Actor = .{ .user = user, .ledger = ledger, .role = .owner };

    const slow = try backend.begin(scratch, actor);
    var before = try slow.ledger.load(gpa, ledger);
    defer before.replica.deinit();

    // Who is not a member of the ledger does not read it, whatever the guard had found before.
    const stranger = try backend.begin(scratch, .{ .user = @splat(9), .ledger = ledger, .role = .owner });
    try expectError(error.NotFound, stranger.ledger.load(gpa, ledger));
    stranger.abandon();

    // Someone keeps a group meanwhile, in a transaction of its own.
    const other = try backend.begin(scratch, actor);
    var theirs = try other.ledger.load(gpa, ledger);
    defer theirs.replica.deinit();
    const group: @import("domain/replication/event.zig").Payload = .{ .group_saved = .{ .id = ids.random(io), .name = "Reforma" } };
    const replication = @import("application/usecases/replication_use_case.zig");
    try std.testing.expectEqual(null, try replication.change(io, scratch, &theirs.replica, @splat(9), &.{group}));
    try std.testing.expectEqual(1, try other.ledger.keep(scratch, &theirs.replica, &.{group}, theirs.version));
    try other.finish(true);

    // The first request still sees the ledger as it began, whole; writing over the change is a conflict.
    var again = try slow.ledger.load(gpa, ledger);
    defer again.replica.deinit();
    try std.testing.expectEqual(before.version, again.version);
    try std.testing.expectEqual(0, again.replica.ledger.projects.groups.count());
    try expectError(error.Conflict, slow.ledger.keep(scratch, &before.replica, &.{}, before.version));
    slow.abandon();

    // So is a write outside the version of the ledger: renaming what someone renamed since.
    const first = try backend.begin(scratch, actor);
    _ = try first.directory.ledgers(scratch);
    const second = try backend.begin(scratch, actor);
    try second.directory.rename(ledger, "Lar");
    try second.finish(true);
    try expectError(error.Conflict, first.directory.rename(ledger, "Sítio"));
    first.abandon();

    // Out of the ledger, or only reading it, no change is kept, whatever the guard had found before.
    try owner.exec("update finance.ledger_member set txt_role = 'READER' where cod_user = $1", &.{ids.text(user, &text)});
    const late = try backend.begin(scratch, actor);
    var last = try late.ledger.load(gpa, ledger);
    defer last.replica.deinit();
    try expectError(error.Conflict, late.ledger.keep(scratch, &last.replica, &.{}, last.version));
    late.abandon();
    try std.testing.expectEqual(2, pool.idleCount());
}

/// Removes the ledger `key` from another thread: as the server does, or as the user of the standalone.
const Removal = struct {
    unit: ?backends.Unit = null,
    alice: ?*persistence.Connection = null,
    ledger: @import("domain/shared/id.zig").Id,
    failed: ?anyerror = null,

    fn run(self: *Removal) void {
        self.remove() catch |err| {
            self.failed = err;
        };
    }

    fn remove(self: *Removal) !void {
        if (self.unit) |unit| return unit.directory.removeLedger(self.ledger);
        var text: [36]u8 = undefined;
        try self.alice.?.exec("select finance.remove_ledger($1)", &.{@import("domain/shared/id.zig").text(self.ledger, &text)});
    }
};

test "removing a ledger waits for a change on its way, with no deadlock" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    const server: Server = try .init(scratch);
    const owner = try server.owner();
    defer owner.close();
    _ = try migrator.migrate(gpa, owner);
    const people: People = try .init();
    defer people.drop(owner);

    const provisioning = @import("infrastructure/persistence/schema/provisioning.zig");
    try provisioning.createUser(gpa, io, owner, .{ .login = people.login(0), .name = "Someone", .password = "pencil" });
    const alice = try server.as(people.login(0), "pencil");
    defer alice.close();
    const ids = @import("domain/shared/id.zig");
    var key_buffer: [36]u8 = undefined;
    const key_text = try single(alice, "select finance.create_ledger('Casa')", &.{}, &key_buffer);
    const ledger = ids.parse(key_text).?;
    try alice.exec(insert_transaction, &.{key_text});
    try alice.exec("insert into finance.transaction_split (cod_ledger, id_split, cod_transaction, cod_account, num_split, dec_amount) " ++
        "select $1, gen_random_uuid(), t.id_transaction, a.id_account, 1, 1 " ++
        "from finance.transaction t, finance.account a where t.cod_ledger = $1 and a.cod_ledger = $1 and a.num_sequence = 1", &.{key_text});
    var user_buffer: [36]u8 = undefined;
    const user = ids.parse(try single(alice, "select app.current_user_id()", &.{}, &user_buffer)).?;

    var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = server.options };
    var pool = try pg.Pool.init(gpa, io, "test", pg.poolFactory(&source), .{ .max_size = 1 });
    defer pool.deinit();
    var postgres: backends.Postgres = .{ .gpa = gpa, .io = io, .pool = &pool };
    const unit = try postgres.backend().begin(scratch, .{ .user = user, .ledger = ledger, .role = .owner });

    // The server, whose transaction sees one instant, is told to read again; the standalone goes on after the change.
    var removals = [_]Removal{ .{ .ledger = ledger, .unit = unit }, .{ .ledger = ledger, .alice = alice } };
    for (&removals) |*removal| {
        try owner.exec("begin", &.{});
        try owner.exec("update finance.ledger set num_version = num_version + 1 where id_ledger = $1", &.{key_text});
        const thread = try std.Thread.spawn(.{}, Removal.run, .{removal});
        concurrency.nap(io, 200);
        try owner.exec("update finance.transaction_split set txt_memo = 'x' where cod_ledger = $1", &.{key_text});
        try owner.exec("commit", &.{});
        thread.join();
        if (removal.unit) |begun| begun.abandon();
    }
    try std.testing.expectEqual(error.Conflict, removals[0].failed.?);
    try std.testing.expectEqual(null, removals[1].failed);
    try std.testing.expectEqual(0, try count(owner, "select count(*) from finance.ledger where id_ledger = $1", &.{key_text}));
}

test "the server cancels a statement past its limit and the connection goes on; a migration has none" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var server: Server = try .init(arena.allocator());
    server.options.timeouts.statement_ms = 100;
    const connection = try server.owner();
    defer connection.close();
    try expectError(error.Postgres, connection.exec("select pg_sleep(5)", &.{}));
    try std.testing.expectEqualStrings("57014", connection.lastCode());
    try connection.setTimeouts(server.options.timeouts.unlimited());
    try connection.exec("select pg_sleep(0.3)", &.{});
    try connection.ping();

    // The connection of the claim gets the limits back once the migrations ran.
    const claimed = try startup.prepare(gpa, io, server.options, .shared);
    defer claimed.close();
    try expectError(error.Postgres, claimed.exec("select pg_sleep(5)", &.{}));
    // The server notices a `dracma` that vanished, and lets the claim go, in about a minute.
    var out: [32]u8 = undefined;
    const watched = "select current_setting('tcp_user_timeout') || ' ' || current_setting('tcp_keepalives_idle')";
    try std.testing.expectEqualStrings("60000 30", try single(claimed, watched, &.{}, &out));
}

test "a transaction left open and idle ends on the server, and its connection is not kept" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = server.options };
    source.options.timeouts.idle_transaction_ms = 100;
    var pool = try pg.Pool.init(gpa, io, "test", pg.poolFactory(&source), .{ .max_size = 1, .validate_on_acquire = false });
    defer pool.deinit();
    const lease = try pool.acquire();
    try lease.object.exec("begin", &.{});
    concurrency.nap(io, 400);
    try std.testing.expect(std.meta.isError(lease.object.exec("select 1", &.{})));
    pool.release(lease);
    try std.testing.expectEqual(0, pool.size());
    // Given back in a transaction: closed too.
    const open = try pool.acquire();
    try open.object.exec("begin", &.{});
    pool.release(open);
    try std.testing.expectEqual(0, pool.size());
}

test "the legs of a transaction go past 999" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    const owner = try server.owner();
    defer owner.close();
    _ = try migrator.migrate(gpa, owner);
    var out: [32]u8 = undefined;
    const kind = "select data_type from information_schema.columns " ++
        "where table_schema = 'finance' and table_name = 'transaction_split' and column_name = 'num_split'";
    try std.testing.expectEqualStrings("integer", try single(owner, kind, &.{}, &out));
}

/// A fiber that runs one slow query on a connection of `pool`, then gives it back.
const SlowQuery = struct {
    fiber: concurrency.Fiber = undefined,
    pool: *pg.Pool,
    seconds: []const u8,
    ok: bool = false,
    done: std.Io.Event = .unset,

    fn body(fiber: *concurrency.Fiber) void {
        const self: *SlowQuery = @fieldParentPtr("fiber", fiber);
        const lease = self.pool.acquire() catch return;
        defer self.pool.release(lease);
        lease.object.exec("select pg_sleep($1::float8)", &.{self.seconds}) catch return;
        self.ok = true;
    }

    fn finished(fiber: *concurrency.Fiber) void {
        const self: *SlowQuery = @fieldParentPtr("fiber", fiber);
        self.done.set(io);
    }

    /// Runs every query in its own fiber, all at once; their time in milliseconds, and how many went through.
    fn all(queries: []SlowQuery, reactor: anytype) !struct { i64, usize } {
        const start = std.Io.Clock.awake.now(io).toMilliseconds();
        for (queries) |*query| {
            try query.fiber.init(reactor, .{ .body = body, .finished = finished }, .{});
            try query.fiber.start();
        }
        var ok: usize = 0;
        for (queries) |*query| {
            query.done.waitUncancelable(io);
            query.fiber.deinit();
            ok += @intFromBool(query.ok);
        }
        return .{ std.Io.Clock.awake.now(io).toMilliseconds() - start, ok };
    }
};

test "slow queries in fibers leave their one thread free, and more fibers than connections wait parked" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    var threads = try concurrency.ThreadPool.init(gpa, io, .{ .size = 1 });
    try threads.start();
    defer threads.deinit();
    var reactor = try concurrency.Reactor.init(gpa, io, &threads, .{ .slots = 64 });
    try reactor.start();
    defer reactor.deinit();
    var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = server.options };
    var pool = try pg.Pool.init(gpa, io, "fibers", pg.poolFactory(&source), .{ .max_size = 4, .acquire_timeout_ms = 10_000 });
    defer pool.deinit();

    var warm: [4]SlowQuery = @splat(.{ .pool = &pool, .seconds = "0" });
    _, const opened = try SlowQuery.all(&warm, &reactor);
    try std.testing.expectEqual(4, opened);

    // Four queries of 0.3 s on one thread: they wait together, not one after the other.
    var together: [4]SlowQuery = @splat(.{ .pool = &pool, .seconds = "0.3" });
    const four_ms, const four = try SlowQuery.all(&together, &reactor);
    try std.testing.expectEqual(4, four);
    try std.testing.expect(four_ms < 900);

    // Twelve queries of 0.2 s over four connections: three rounds, the waiting fibers parked.
    var queued: [12]SlowQuery = @splat(.{ .pool = &pool, .seconds = "0.2" });
    const twelve_ms, const twelve = try SlowQuery.all(&queued, &reactor);
    try std.testing.expectEqual(12, twelve);
    try std.testing.expect(twelve_ms >= 600 and twelve_ms < 1800);
    try std.testing.expectEqual(4, pool.size());
    try std.testing.expectEqual(4, pool.idleCount());
}

test "stress: a server with room for fewer connections than the pool wants serves everyone with those it gives" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    const owner = try server.owner();
    defer owner.close();
    _ = try migrator.migrate(gpa, owner);
    const people: People = try .init();
    defer people.drop(owner);

    const provisioning = @import("infrastructure/persistence/schema/provisioning.zig");
    try provisioning.createUser(gpa, io, owner, .{ .login = people.login(0), .name = "Someone", .password = "pencil" });
    var sql: [96]u8 = undefined;
    try owner.exec(try std.fmt.bufPrint(&sql, "alter role \"{s}\" connection limit 2", .{people.login(0)}), &.{});

    var threads = try concurrency.ThreadPool.init(gpa, io, .{ .size = 2 });
    try threads.start();
    defer threads.deinit();
    var reactor = try concurrency.Reactor.init(gpa, io, &threads, .{ .slots = 64 });
    try reactor.start();
    defer reactor.deinit();
    var options = server.options;
    options.user = people.login(0);
    options.password = "pencil";
    var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = options };
    var pool = try pg.Pool.init(gpa, io, "crowded", pg.poolFactory(&source), .{ .max_size = 6, .acquire_timeout_ms = 20_000 });
    defer pool.deinit();
    // The first one is open before the others ask: with none of its own to wait for, a pool fails.
    pool.release(try pool.acquire());

    for (0..3) |_| {
        var queued: [12]SlowQuery = @splat(.{ .pool = &pool, .seconds = "0.05" });
        _, const answered_all = try SlowQuery.all(&queued, &reactor);
        try std.testing.expectEqual(12, answered_all);
        try std.testing.expect(pool.size() <= 2);
        try std.testing.expectEqual(pool.size(), pool.idleCount());
    }
}

/// The server of the stress of slow queries: `/slow` holds a connection for `pg_sleep(0.5)`, any other path answers at
/// once, without the database.
const SlowRoutes = struct {
    const http = @import("commons/protocol/http.zig");

    /// Of `/big`: more than the buffers of the system hold, so that a client that does not read holds the answer.
    const big = 8 * 1024 * 1024;

    fn handle(context: ?*anyopaque, arena: std.mem.Allocator, request: *http.Request) anyerror!http.Response {
        if (std.mem.eql(u8, request.path, "/big")) {
            const body = try arena.alloc(u8, big);
            @memset(body, 'x');
            return http.Response.init(.ok, body);
        }
        if (!std.mem.eql(u8, request.path, "/slow")) return http.Response.init(.ok, "fast");
        const pool: *pg.Pool = @ptrCast(@alignCast(context));
        const lease = try pool.acquire();
        defer pool.release(lease);
        try lease.object.exec("select pg_sleep(0.5)", &.{});
        return http.Response.init(.ok, "slow");
    }

    /// One request on its own connection; whether the answer was 200, and its time in milliseconds.
    fn get(port: u16, target: []const u8) struct { bool, i64 } {
        const start = std.Io.Clock.awake.now(io).toMilliseconds();
        const ok = fetch(port, target) catch false;
        return .{ ok, std.Io.Clock.awake.now(io).toMilliseconds() - start };
    }

    fn fetch(port: u16, target: []const u8) !bool {
        const address = try std.Io.net.IpAddress.parse("127.0.0.1", port);
        const stream = try address.connect(io, .{ .mode = .stream });
        defer stream.close(io);
        var out: [256]u8 = undefined;
        var writer = stream.writer(io, &out);
        try writer.interface.print("GET {s} HTTP/1.1\r\nhost: test\r\nconnection: close\r\n\r\n", .{target});
        try writer.interface.flush();
        var in: [1024]u8 = undefined;
        var reader = stream.reader(io, &in);
        const line = try reader.interface.takeDelimiterExclusive('\n');
        return std.mem.startsWith(u8, line, "HTTP/1.1 200");
    }

    const Slow = struct {
        port: u16,
        ok: bool = false,
        thread: std.Thread = undefined,

        fn run(self: *Slow) void {
            self.ok, _ = get(self.port, "/slow");
        }
    };
};

test "stress: slow queries hold the database, and a request that needs none still answers at once" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    var threads = try concurrency.ThreadPool.init(gpa, io, .{ .size = 2 });
    try threads.start();
    defer threads.deinit();
    var reactor = try concurrency.Reactor.init(gpa, io, &threads, .{ .slots = 256 });
    try reactor.start();
    defer reactor.deinit();
    var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = server.options };
    var pool = try pg.Pool.init(gpa, io, "slow", pg.poolFactory(&source), .{ .max_size = 2, .acquire_timeout_ms = 30_000 });
    defer pool.deinit();
    var http = @import("commons/protocol/http.zig").Server.init(gpa, io, .{ .handler = .{ .context = &pool, .call = SlowRoutes.handle } });
    try http.start(0, &reactor);
    defer http.stop();

    // Eight slow requests over two threads and two connections: four rounds of 0.5 s.
    var slow: [8]SlowRoutes.Slow = @splat(.{ .port = http.port() });
    for (&slow) |*request| request.thread = try std.Thread.spawn(.{}, SlowRoutes.Slow.run, .{request});
    std.Io.sleep(io, .fromMilliseconds(150), .awake) catch {};
    var slowest: i64 = 0;
    for (0..5) |_| {
        const ok, const ms = SlowRoutes.get(http.port(), "/fast");
        try std.testing.expect(ok);
        slowest = @max(slowest, ms);
    }
    for (&slow) |*request| request.thread.join();
    for (slow) |request| try std.testing.expect(request.ok);
    try std.testing.expect(slowest < 250);
    try std.testing.expectEqual(2, pool.idleCount());
}

test "stress: the health of Administração, with the pool held by slow queries, answers at once and says the pool is full" {
    const ServerProbe = @import("infrastructure/http/server/server_probe.zig").ServerProbe;
    const sessions = @import("infrastructure/http/server/sessions.zig");
    const health = @import("domain/admin/health.zig");
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    var threads = try concurrency.ThreadPool.init(gpa, io, .{ .size = 2 });
    try threads.start();
    defer threads.deinit();
    var reactor = try concurrency.Reactor.init(gpa, io, &threads, .{ .slots = 256 });
    try reactor.start();
    defer reactor.deinit();
    var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = server.options };
    var pool = try pg.Pool.init(gpa, io, "slow", pg.poolFactory(&source), .{ .max_size = 2, .acquire_timeout_ms = 30_000 });
    defer pool.deinit();
    var http = @import("commons/protocol/http.zig").Server.init(gpa, io, .{ .handler = .{ .context = &pool, .call = SlowRoutes.handle } });
    try http.start(0, &reactor);
    defer http.stop();
    const process = @import("infrastructure/health/process.zig").Process.begin(io, null);
    const meter: @import("commons/protocol/http.zig").Meter = .{};
    var open = sessions.Sessions.init(gpa, io, .{});
    defer open.deinit();
    var probe: ServerProbe = .{ .process = &process, .pool = &pool, .threads = &threads, .meter = &meter, .sessions = &open, .max_connections = 256 };

    // Free, the database is measured on a connection of the pool, given back.
    const calm = try probe.probe().sample(arena.allocator());
    try std.testing.expect(calm.database.round_trip_us != null);
    try std.testing.expectEqual(2, calm.pool.?.max);

    // Eight slow requests over two connections: four rounds of 0.5 s, the pool held all along, with requests waiting.
    var slow: [8]SlowRoutes.Slow = @splat(.{ .port = http.port() });
    for (&slow) |*request| request.thread = try std.Thread.spawn(.{}, SlowRoutes.Slow.run, .{request});
    std.Io.sleep(io, .fromMilliseconds(150), .awake) catch {};
    var slowest: i64 = 0;
    var full: usize = 0;
    for (0..5) |_| {
        const start = std.Io.Clock.awake.now(io).toMilliseconds();
        const sample = try probe.probe().sample(arena.allocator());
        slowest = @max(slowest, std.Io.Clock.awake.now(io).toMilliseconds() - start);
        if (sample.database.unmeasured == .pool_full and sample.pool.?.lent == 2 and sample.pool.?.waiting > 0) full += 1;
        const report = try health.report(arena.allocator(), sample);
        try std.testing.expect(report.cards.len > 0);
        std.Io.sleep(io, .fromMilliseconds(100), .awake) catch {};
    }
    for (&slow) |*request| request.thread.join();
    for (slow) |request| try std.testing.expect(request.ok);
    try std.testing.expect(slowest < 100);
    // One of the looks may fall on the instant between two rounds, when a connection changes hands.
    try std.testing.expect(full >= 4);
    try std.testing.expectEqual(2, pool.idleCount());
}

/// A client that sends `text` and then nothing: it neither finishes its request nor reads the answer.
fn stalled(port: u16, text: []const u8) !std.Io.net.Stream {
    const address = try std.Io.net.IpAddress.parse("127.0.0.1", port);
    const stream = try address.connect(io, .{ .mode = .stream });
    errdefer stream.close(io);
    var out: [256]u8 = undefined;
    var writer = stream.writer(io, &out);
    try writer.interface.writeAll(text);
    try writer.interface.flush();
    return stream;
}

test "stress: slow clients and a pool held by slow queries leave the server answering, and are let go in time" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    var threads = try concurrency.ThreadPool.init(gpa, io, .{ .size = 2 });
    try threads.start();
    defer threads.deinit();
    var reactor = try concurrency.Reactor.init(gpa, io, &threads, .{ .slots = 512 });
    try reactor.start();
    defer reactor.deinit();
    var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = server.options };
    var pool = try pg.Pool.init(gpa, io, "slow", pg.poolFactory(&source), .{ .max_size = 2, .acquire_timeout_ms = 30_000 });
    defer pool.deinit();
    var http = @import("commons/protocol/http.zig").Server.init(gpa, io, .{
        .handler = .{ .context = &pool, .call = SlowRoutes.handle },
        .request_timeout_ms = 1500,
        .arrival_timeout_ms = 2000,
    });
    try http.start(0, &reactor);
    defer http.stop();

    // Half never finish their request, and some never read a large answer.
    var clients: [128]std.Io.net.Stream = undefined;
    var opened: usize = 0;
    defer for (clients[0..opened]) |client| client.close(io);
    for (&clients, 0..) |*client, at| {
        const request = if (at % 16 == 0) "GET /big HTTP/1.1\r\nhost: test\r\n\r\n" else "GET /slow HTTP/1.1\r\nhost: te";
        client.* = try stalled(http.port(), request);
        opened += 1;
    }

    // With all of them there, eight requests of the database over two connections, and others that need none.
    var slow: [8]SlowRoutes.Slow = @splat(.{ .port = http.port() });
    for (&slow) |*request| request.thread = try std.Thread.spawn(.{}, SlowRoutes.Slow.run, .{request});
    std.Io.sleep(io, .fromMilliseconds(150), .awake) catch {};
    var slowest: i64 = 0;
    for (0..5) |_| {
        const ok, const ms = SlowRoutes.get(http.port(), "/fast");
        try std.testing.expect(ok);
        slowest = @max(slowest, ms);
    }
    const crowded = http.openCount();
    for (&slow) |*request| request.thread.join();
    for (slow) |request| try std.testing.expect(request.ok);

    // The server lets go of every one of them by itself, within its limits, and no connection of the database stays lent.
    for (0..1000) |_| {
        if (http.openCount() == 0) break;
        std.Io.sleep(io, .fromMilliseconds(10), .awake) catch {};
    }
    std.debug.print("\nslow clients: {d} open while the others were served, the slowest of them in {d} ms\n", .{ crowded, slowest });
    try std.testing.expect(crowded >= clients.len);
    try std.testing.expect(slowest < 250);
    try std.testing.expectEqual(0, http.openCount());
    try std.testing.expectEqual(2, pool.idleCount());
}

test "stress: a pool with no room in time refuses the requests over it, and serves again afterwards" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    var threads = try concurrency.ThreadPool.init(gpa, io, .{ .size = 2 });
    try threads.start();
    defer threads.deinit();
    var reactor = try concurrency.Reactor.init(gpa, io, &threads, .{ .slots = 256 });
    try reactor.start();
    defer reactor.deinit();
    var source = pg.PoolSource{ .gpa = gpa, .io = io, .options = server.options };
    var pool = try pg.Pool.init(gpa, io, "short", pg.poolFactory(&source), .{ .max_size = 2, .acquire_timeout_ms = 100 });
    defer pool.deinit();
    var http = @import("commons/protocol/http.zig").Server.init(gpa, io, .{ .handler = .{ .context = &pool, .call = SlowRoutes.handle } });
    try http.start(0, &reactor);
    defer http.stop();

    for (0..3) |_| {
        var slow: [16]SlowRoutes.Slow = @splat(.{ .port = http.port() });
        for (&slow) |*request| request.thread = try std.Thread.spawn(.{}, SlowRoutes.Slow.run, .{request});
        for (&slow) |*request| request.thread.join();
        var served: usize = 0;
        for (slow) |request| served += @intFromBool(request.ok);
        // Two connections, each held 500 ms: only the first two get one within 100 ms.
        try std.testing.expect(served >= 2 and served < slow.len);
        const ok, _ = SlowRoutes.get(http.port(), "/slow");
        try std.testing.expect(ok);
        try std.testing.expectEqual(2, pool.idleCount());
    }
}

const startup = @import("infrastructure/persistence/schema/startup.zig");

/// Cuts the connection of the claim, as a restart of the server or a network that falls, and waits for it to be gone.
fn severed(owner: *persistence.Connection, holder: *startup.Holder) !void {
    var out: [16]u8 = undefined;
    const pid = try single(holder.borrow().?, "select pg_backend_pid()", &.{}, &out);
    holder.giveBack();
    try owner.exec("select pg_terminate_backend($1::int)", &.{pid});
    for (0..100) |_| {
        if (try count(owner, "select count(*) from pg_stat_activity where pid = $1::int", &.{pid}) == 0) return;
        try owner.exec("select pg_sleep(0.02)", &.{});
    }
    return error.StillConnected;
}

/// Waits, 5 s at most, for the watch to see the claim as `held`.
fn waitFor(holder: *startup.Holder, held: bool) !void {
    for (0..500) |_| {
        if (holder.holding() == held) return;
        concurrency.nap(io, 10);
    }
    return error.TestTimedOut;
}

test "a claim whose connection falls is seen lost, stops the writes, and is taken again when it can be" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const server: Server = try .init(arena.allocator());
    const owner = try server.owner();
    defer owner.close();
    var holder: startup.Holder = .{ .gpa = gpa, .io = io, .options = server.options, .kind = .exclusive };
    defer holder.release();
    // Never taken, it is left alone.
    startup.Holder.watch(&holder);
    try std.testing.expect(!holder.holding());
    try std.testing.expect(try holder.take());
    try std.testing.expect(holder.holding());

    // Another `dracma` takes the database in between: the claim is lost until it leaves.
    try severed(owner, &holder);
    var other: startup.Holder = .{ .gpa = gpa, .io = io, .options = server.options, .kind = .shared };
    defer other.release();
    try std.testing.expect(try other.take());
    var watch: startup.Watch = undefined;
    try watch.start(&holder);
    defer watch.stop();
    try waitFor(&holder, false);
    try std.testing.expect(!try holder.take());
    try std.testing.expect(!holder.confirm());
    other.release();
    try waitFor(&holder, true);
    try std.testing.expectEqual(2, holder.taken.load(.acquire));
    try std.testing.expect(!try other.take());

    // With nobody else, the watch takes it again alone.
    try severed(owner, &holder);
    for (0..500) |_| {
        if (holder.taken.load(.acquire) == 3) break;
        concurrency.nap(io, 10);
    }
    try std.testing.expectEqual(3, holder.taken.load(.acquire));
    try std.testing.expect(holder.confirm());
}

test "the standalone without its claim writes nothing, and reads the ledger again before it writes" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    const server: Server = try .init(scratch);
    const owner = try server.owner();
    defer owner.close();
    var holder: startup.Holder = .{ .gpa = gpa, .io = io, .options = server.options, .kind = .exclusive };
    defer holder.release();
    try std.testing.expect(try holder.take());
    const people: People = try .init();
    defer people.drop(owner);
    var directory: PostgresAccessDirectory = .{ .gpa = gpa, .io = io, .options = server.options, .holder = &holder };
    defer directory.deinit();
    const alice: AccessUseCase = .{ .directory = directory.directory() };
    _ = try alice.createUser(.{ .login = people.login(0), .name = "Alice", .password = "pencil12", .repeat = "pencil12" });
    _ = try alice.signIn(people.login(0), "pencil12");
    try std.testing.expect(try alice.createLedger(scratch, "Casa") == null);
    var finance: FinanceLedger = .{ .directory = &directory };
    var book = try books.Book.attach(gpa, io, finance.store(), (try alice.ledgers(scratch))[0].id);
    defer book.close();
    const group: @import("domain/replication/event.zig").Payload = .{ .group_saved = .{ .id = @splat(40), .name = "Casa" } };

    // Another `dracma` came in when the connection of the claim fell: refused at once, with no watch.
    try severed(owner, &holder);
    var other: startup.Holder = .{ .gpa = gpa, .io = io, .options = server.options, .kind = .shared };
    defer other.release();
    try std.testing.expect(try other.take());
    try std.testing.expectEqualStrings("storage.unclaimed", (try book.write(scratch, &.{group})).?.key);
    try expectError(error.Unclaimed, alice.createLedger(scratch, "Praia"));
    book.renew();
    try std.testing.expect(!book.ledger().projects.groups.contains(@splat(40)));

    // It left: what it may have written is read before anything is written over it.
    other.release();
    try std.testing.expectEqualStrings("ledger.changed", (try book.write(scratch, &.{group})).?.key);
    book.renew();
    try std.testing.expect(!book.ledger().projects.groups.contains(@splat(40)));
    try std.testing.expect(try book.write(scratch, &.{group}) == null);
}

test "the standalone whose session falls goes back to Entrar, and goes on after it" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    const server: Server = try .init(scratch);
    const owner = try server.owner();
    defer owner.close();
    _ = try migrator.migrate(gpa, owner);
    const people: People = try .init();
    defer people.drop(owner);
    var directory: PostgresAccessDirectory = .{ .gpa = gpa, .io = io, .options = server.options };
    defer directory.deinit();
    const alice: AccessUseCase = .{ .directory = directory.directory() };
    _ = try alice.createUser(.{ .login = people.login(0), .name = "Alice", .password = "pencil12", .repeat = "pencil12" });
    _ = try alice.signIn(people.login(0), "pencil12");
    try std.testing.expect(try alice.createLedger(scratch, "Casa") == null);
    const casa = (try alice.ledgers(scratch))[0].id;
    var finance: FinanceLedger = .{ .directory = &directory };
    var book = try books.Book.attach(gpa, io, finance.store(), casa);
    defer book.close();
    const group: @import("domain/replication/event.zig").Payload = .{ .group_saved = .{ .id = @splat(40), .name = "Casa" } };

    // Cut by the user itself, from another connection.
    const cut = "select pg_terminate_backend(pid, 5000) from pg_stat_activity where usename = session_user and pid <> pg_backend_pid()";
    const killer = try server.as(people.login(0), "pencil12");
    defer killer.close();
    try killer.exec(cut, &.{});
    try std.testing.expectEqualStrings("access.session.expired", (try book.write(scratch, &.{group})).?.key);
    try std.testing.expect(book.expired);
    try expectError(error.Expired, alice.ledgers(scratch));
    try expectError(error.Expired, alice.createLedger(scratch, "Praia"));
    try expectError(error.Expired, finance.store().load(gpa, casa));

    alice.signOut();
    _ = try alice.signIn(people.login(0), "pencil12");
    try std.testing.expectEqual(1, (try alice.ledgers(scratch)).len);
    // The preferences, on the session of the user.
    const settings = directory.directory().settings;
    try settings.keep(&.{.{ .name = "THEME", .value = "dark" }});
    try settings.keep(&.{.{ .name = "THEME", .value = "light" }});
    const preferred = try settings.load(scratch);
    try std.testing.expectEqual(1, preferred.len);
    try std.testing.expectEqualStrings("light", preferred[0].value);
    // Found out by a list, not by a write: the same.
    try killer.exec(cut, &.{});
    try expectError(error.Expired, alice.ledgers(scratch));
}
