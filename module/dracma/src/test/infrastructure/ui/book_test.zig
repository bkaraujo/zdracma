const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;

const statements = @import("domain/ledger/statement.zig");
const ids = @import("domain/shared/id.zig");
const actions = @import("infrastructure/ui/shell/actions.zig");
const books = @import("infrastructure/ui/shell/book.zig");
const homes = @import("infrastructure/ui/shell/home.zig");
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

    const date = @import("domain/shared/date.zig");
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
    try expect(book.ledger().chart.get(id).inactive);
    try expect(try actions.deleteAccount(&book, a, .{ .account = id }) == null);
    try expect(book.ledger().chart.find(id) == null);
    try actions.close(&book, a, .{ .year = 2026, .month = 11 });
    try expect(book.ledger().isClosed(.{ .year = 2026, .month = 11, .day = 30 }));
    try equal(@as(u8, 0), samples.rootOf(chart, .bank)[0]);
    try expect(actions.today(io).year >= 2026);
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
    const spec: @import("domain/ledger/chart_edit.zig").CreateSpec = .{ .id = @splat(20), .name = "Banco", .parent = memory.roots[0], .type = .bank };

    try expect(try actions.createAccount(&book, scratch, spec) == null);
    try equal(@as(u32, 1), ledgers.kept);
    try equal(@as(usize, 6), book.ledger().chart.accounts.count());

    ledgers.fails = error.Denied;
    try expect(try actions.createAccount(&book, scratch, spec) == null);
    try std.testing.expectEqualStrings(books.denied, book.notice.text());
    try equal(@as(usize, 5), book.ledger().chart.accounts.count());

    ledgers.fails = error.NoDatabase;
    ledgers.unreadable = true;
    try expect(try actions.createAccount(&book, scratch, spec) == null);
    try std.testing.expectEqualStrings(books.unkept, book.notice.text());
    try equal(@as(usize, 6), book.ledger().chart.accounts.count());
    try std.testing.expectError(error.NoDatabase, library.open(id));
}
