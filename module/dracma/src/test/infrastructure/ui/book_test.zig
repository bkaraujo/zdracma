const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;

const statements = @import("domain/ledger.zig").statement;
const ids = @import("domain/shared.zig").id;
const actions = @import("infrastructure/ui/shell.zig").actions;
const books = @import("infrastructure/ui/shell.zig").book;
const homes = @import("infrastructure/ui/shell.zig").home;
const samples = @import("infrastructure/ui/shell/sample.zig");

test "the home is in XDG_DATA_HOME, else under HOME" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("/data/dracma", (try homes.path(a, "/data", "/home/bruno")).?);
    try std.testing.expectEqualStrings("/home/bruno/.local/share/dracma", (try homes.path(a, "", "/home/bruno")).?);
    try std.testing.expectEqualStrings("/home/bruno/.local/share/dracma", (try homes.path(a, null, "/home/bruno")).?);
    try equal(@as(?[]const u8, null), try homes.path(a, null, ""));
    try equal(@as(?[]const u8, null), try homes.path(a, null, null));
}

test "the ids of the device and of the ledger are made once" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const first = try homes.load(io, tmp.dir, arena.allocator());
    const again = try homes.load(io, tmp.dir, arena.allocator());
    try expect(ids.eql(first.device, again.device));
    try expect(ids.eql(first.ledger, again.ledger));
    try expect(!ids.eql(first.device, first.ledger));
    try tmp.dir.writeFile(io, .{ .sub_path = homes.ledger_file, .data = "not an id" });
    try std.testing.expectError(error.Corrupt, homes.load(io, tmp.dir, arena.allocator()));
    try tmp.dir.deleteFile(io, homes.device_file);
    try tmp.dir.createDirPath(io, homes.device_file);
    if (homes.load(io, tmp.dir, arena.allocator())) |_| return error.TestExpectedError else |_| {}
}

const ledger: ids.Id = @splat(3);
const device: ids.Id = @splat(4);

test "a new ledger is made with its roots, and a change survives reopening" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var book: books.Book = try .open(gpa, io, tmp.dir, a, ledger, device);
    try equal(@as(usize, 5), book.ledger().chart.accounts.count());
    const assets = samples.rootOf(&book.ledger().chart, .asset);
    const id = ids.random(io);
    try expect(try actions.createAccount(&book, a, .{ .id = id, .name = "Bancos", .type = .asset, .parent = assets }) == null);
    const refused = try actions.createAccount(&book, a, .{ .id = ids.random(io), .name = "B", .type = .asset, .parent = assets });
    try std.testing.expectEqualStrings("account.name.min_length", refused.?.key);
    try equal(@as(u64, 2), book.version);
    book.close();
    var reopened: books.Book = try .open(gpa, io, tmp.dir, a, ledger, device);
    defer reopened.close();
    try equal(@as(usize, 6), reopened.ledger().chart.accounts.count());
    try std.testing.expectEqualStrings("Bancos", reopened.ledger().chart.get(id).name);
    try expect(reopened.clock.last.value() >= book.clock.last.value());
}

test "the example ledger, and the changes of accounts and transactions" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var book: books.Book = try .open(gpa, io, tmp.dir, a, ledger, device);
    defer book.close();

    const date = @import("commons/time.zig").date;
    const today: date.Date = .{ .year = 2026, .month = 12, .day = 15 };
    try samples.fill(&book, a, today);
    const chart = &book.ledger().chart;
    try expect(chart.accounts.count() > 30);
    try expect(book.ledger().transactions.all().len > 80);
    try std.testing.expectError(error.Refused, samples.fill(&book, a, today));
    const first = book.ledger().transactions.all()[0];
    try expect(try actions.deleteTransaction(&book, a, first.id) == null);
    try std.testing.expectEqualStrings("transaction.not_found", (try actions.deleteTransaction(&book, a, first.id)).?.key);
    const root = samples.rootOf(chart, .expense);
    const id = ids.random(io);
    try expect(try actions.createAccount(&book, a, .{ .id = id, .name = "Pets", .type = .expense, .parent = root }) == null);
    try expect(try actions.changeAccount(&book, a, .{ .id = id, .name = "Animais", .type = .expense, .parent = root }) == null);
    try expect(try actions.freezeAccount(&book, a, id, true) == null);
    // The days of closing and of payment of a card, which the form does not ask, stay.
    const card = for (chart.accounts.values()) |account| {
        if (account.closing_day != null) break account;
    } else return error.NoCard;
    try expect(try actions.changeAccount(&book, a, .{ .id = card.id, .name = "Outro", .type = .credit, .parent = card.parent }) == null);
    try std.testing.expectEqualStrings("Outro", chart.get(card.id).name);
    try equal(card.closing_day, chart.get(card.id).closing_day);
    try equal(card.due_day, chart.get(card.id).due_day);
    try expect(book.ledger().chart.get(id).inactive);
    try expect(try actions.deleteAccount(&book, a, .{ .account = id }) == null);
    try expect(book.ledger().chart.find(id) == null);
    try expect(try actions.close(&book, a, .{ .year = 2026, .month = 11 }) == null);
    try std.testing.expectEqualStrings("ledger.period.range", (try actions.close(&book, a, .{ .year = 10000, .month = 1 })).?.key);
    try expect(book.ledger().isClosed(.{ .year = 2026, .month = 11, .day = 30 }));
    try equal(@as(u8, 0), samples.rootOf(chart, .bank)[0]);
}

test "a book of the database keeps each change in the store; one refused is undone and said" {
    const memory = @import("../../application/memory_ledgers.zig");
    var ledgers: memory.MemoryLedgers = .{};
    const library: books.Library = .{ .gpa = gpa, .io = io, .store = ledgers.store() };
    const id: ids.Id = @splat(9);
    var book = try library.open(id);
    defer book.close();
    try expect(book.journal == null);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    const spec: @import("domain/ledger.zig").chart.edit.CreateSpec = .{ .id = @splat(20), .name = "Banco", .parent = memory.roots[0], .type = .bank };

    try expect(try actions.createAccount(&book, scratch, spec) == null);
    try equal(@as(u32, 1), ledgers.kept);
    try equal(@as(usize, 6), book.ledger().chart.accounts.count());

    const strings = std.testing.expectEqualStrings;
    ledgers.fails = error.Denied;
    const other: @TypeOf(spec) = .{ .id = @splat(21), .name = "Carteira", .parent = memory.roots[0], .type = .cash };
    const shown = book.ledger().chart.get(spec.id).name;
    const before = book.stamp();
    try strings("ledger.write.denied", (try actions.createAccount(&book, scratch, other)).?.key);
    try strings("", book.notice.text());
    // What the frame painted is still there, and nothing is decided on it, until the next one.
    try strings("Banco", shown);
    try strings("ledger.write.again", (try actions.createAccount(&book, scratch, other)).?.key);
    book.renew();
    try equal(@as(usize, 5), book.ledger().chart.accounts.count());
    try expect(!std.meta.eql(before.reading, book.stamp().reading));
}

test "a change refused with the ledger out of reach is put back, and no other is taken until it is read" {
    const strings = std.testing.expectEqualStrings;
    const memory = @import("../../application/memory_ledgers.zig");
    var ledgers: memory.MemoryLedgers = .{ .keeps = true };
    defer ledgers.deinit();
    const library: books.Library = .{ .gpa = gpa, .io = io, .store = ledgers.store() };
    var book = try library.open(@splat(9));
    defer book.close();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    const spec: @import("domain/ledger.zig").chart.edit.CreateSpec = .{ .id = @splat(20), .name = "Banco", .parent = memory.roots[0], .type = .bank };
    try expect(try actions.createAccount(&book, scratch, spec) == null);

    ledgers.fails = error.NoDatabase;
    ledgers.unreadable = error.Unreachable;
    try strings("ledger.write.failed", (try actions.deleteAccount(&book, scratch, .{ .account = spec.id })).?.key);
    book.renew();
    try strings("Banco", book.ledger().chart.get(spec.id).name);

    ledgers.fails = null;
    try strings("server.unreachable", (try actions.freezeAccount(&book, scratch, spec.id, true)).?.key);
    try equal(@as(u32, 1), ledgers.kept);
    try std.testing.expectError(error.Unreachable, library.open(@splat(9)));

    ledgers.unreadable = null;
    try strings("ledger.write.again", (try actions.freezeAccount(&book, scratch, spec.id, true)).?.key);
    book.renew();
    try equal(@as(u32, 1), ledgers.kept);
    try expect(try actions.createAccount(&book, scratch, spec) == null);
    try equal(@as(u32, 2), ledgers.kept);

    // Someone else's change, not read: it isn't said to be; closed with it still waiting for the frame.
    ledgers.fails = error.Changed;
    ledgers.unreadable = error.Expired;
    try expect(!book.expired);
    try strings("access.session.expired", (try actions.freezeAccount(&book, scratch, spec.id, true)).?.key);
    try expect(book.expired);
}

test "two books opened at the same place and version are not taken for one" {
    const memory = @import("../../application/memory_ledgers.zig");
    var ledgers: memory.MemoryLedgers = .{};
    const library: books.Library = .{ .gpa = gpa, .io = io, .store = ledgers.store() };
    var book = try library.open(@splat(9));
    const first = book.stamp();
    book.close();
    book = try library.open(@splat(9));
    defer book.close();
    try equal(first.version, book.stamp().version);
    try expect(!std.meta.eql(first, book.stamp()));
}

test "a change the disk refuses is said, and neither the ledger nor the journal has it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var book: books.Book = try .open(gpa, io, tmp.dir, a, ledger, device);
    const spec: @import("domain/ledger.zig").chart.edit.CreateSpec = .{
        .id = @splat(20),
        .name = "Bancos",
        .type = .asset,
        .parent = samples.rootOf(&book.ledger().chart, .asset),
    };

    const writing = @import("infrastructure/persistence/journal/journal.zig");
    defer writing.forced_failures = 0;
    writing.forced_failures = 1;
    try std.testing.expectEqualStrings("ledger.write.disk", (try actions.createAccount(&book, a, spec)).?.key);
    try expect(book.ledger().chart.find(spec.id) == null);
    var none: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    try std.testing.expectError(error.OutOfMemory, book.write(none.allocator(), &.{.{ .account_deleted = .{ .account = spec.id } }}));
    book.close();
    book = try .open(gpa, io, tmp.dir, a, ledger, device);
    defer book.close();
    try expect(book.ledger().chart.find(spec.id) == null);
}

test "the window that finds the book open in another one says so" {
    const applications = @import("infrastructure/ui/shell/app.zig");
    const screens = @import("infrastructure/ui/screens/screens.zig");
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var first: applications.Application = .init(gpa);
    defer first.deinit();
    first.adopt(books.Book.open(gpa, io, tmp.dir, a, ledger, device));
    try expect(first.book != null);
    var second: applications.Application = .init(gpa);
    defer second.deinit();
    second.adopt(books.Book.open(gpa, io, tmp.dir, a, ledger, device));
    try expect(second.book == null);
    try std.testing.expectEqualStrings(screens.in_use, second.screens.missing);
    second.adopt(error.Corrupt);
    try std.testing.expectEqualStrings(screens.unopened, second.screens.missing);
}

test "a damaged journal opens up to the damage, and the window says so" {
    const applications = @import("infrastructure/ui/shell/app.zig");
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var book = try books.Book.open(gpa, io, tmp.dir, arena.allocator(), ledger, device);
    const end = book.journal.?.end;
    try book.journal.?.file.writePositionalAll(io, "torn", end);
    book.close();
    var application: applications.Application = .init(gpa);
    defer application.deinit();
    application.adopt(books.Book.open(gpa, io, tmp.dir, arena.allocator(), ledger, device));
    try std.testing.expectEqualStrings(books.damaged, application.book.?.notice.text());
    try expect(application.book.?.said != application.told);
}

test "the example keeps the budget the year already has" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var book: books.Book = try .open(gpa, io, tmp.dir, a, ledger, device);
    defer book.close();
    const pets = @import("domain/shared.zig").id.random(io);
    const expense = samples.rootOf(&book.ledger().chart, .expense);
    try expect(try actions.createAccount(&book, a, .{ .id = pets, .name = "Pets", .type = .expense, .parent = expense }) == null);
    try expect(try actions.saveBudget(&book, a, .{ .year = 2026, .items = &.{.{ .account = pets, .month = 5, .amount = .of(900) }} }) == null);
    try samples.fill(&book, a, .{ .year = 2026, .month = 12, .day = 15 });
    try std.testing.expectEqual(@as(usize, 1), book.ledger().budgets.get(2026).items.len);
}

test "the example takes other names where its own are taken, and is not made over a month closed" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var book: books.Book = try .open(gpa, io, tmp.dir, a, ledger, device);
    defer book.close();
    const today: @import("commons/time.zig").date.Date = .{ .year = 2026, .month = 12, .day = 15 };
    const expense = samples.rootOf(&book.ledger().chart, .expense);
    for ([_][]const u8{ "moradia", "Moradia (exemplo)" }) |name| {
        try expect(try actions.createAccount(&book, a, .{ .id = ids.random(io), .name = name, .type = .expense, .parent = expense }) == null);
    }
    try expect(try actions.saveGroup(&book, a, ids.random(io), "Casa") == null);
    try expect(try actions.saveProject(&book, a, ids.random(io), "Home office", null) == null);
    try expect(try actions.close(&book, a, .{ .year = 2026, .month = 7 }) == null);
    const before = book.ledger().chart.accounts.count();
    try std.testing.expectError(error.Refused, samples.fill(&book, a, today));
    try equal(before, book.ledger().chart.accounts.count());
    try expect(try actions.close(&book, a, .{ .year = 2026, .month = 6 }) == null);
    try samples.fill(&book, a, today);
    const last = for (book.ledger().chart.accounts.values()) |account| {
        if (std.mem.eql(u8, account.name, "Moradia (exemplo 2)")) break account;
    } else return error.NotMade;
    try expect(book.ledger().chart.hasChildren(last.id));
    try equal(@as(usize, 3), book.ledger().projects.groups.count());
    try equal(@as(usize, 4), book.ledger().projects.projects.count());
}

test "the example past the last year is refused" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var book: books.Book = try .open(gpa, io, tmp.dir, arena.allocator(), ledger, device);
    defer book.close();
    try std.testing.expectError(error.Refused, samples.fill(&book, arena.allocator(), .{ .year = 9999, .month = 12, .day = 15 }));
}
