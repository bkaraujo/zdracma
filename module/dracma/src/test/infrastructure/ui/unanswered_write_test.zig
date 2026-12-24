//! A change whose answer did not come: the ledger read again says whether it was kept, so that it is not made twice.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;
const strings = std.testing.expectEqualStrings;

const ledgers = @import("../../application/memory_ledgers.zig");
const chart_edit = @import("domain/ledger/chart_edit.zig");
const actions = @import("infrastructure/ui/shell/actions.zig");
const books = @import("infrastructure/ui/shell/book.zig");
const runners = @import("infrastructure/ui/shell/runner.zig");

const spec: chart_edit.CreateSpec = .{ .id = @splat(20), .name = "Banco", .parent = ledgers.roots[0], .type = .bank };
const other: chart_edit.CreateSpec = .{ .id = @splat(21), .name = "Caixa", .parent = ledgers.roots[0], .type = .bank };

test "a change kept whose answer did not come is not said to have failed" {
    var store: ledgers.MemoryLedgers = .{ .keeps = true, .lost = error.Unreachable };
    defer store.deinit();
    var book = try books.Book.attach(gpa, io, store.store(), @splat(9));
    defer book.close();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    try expect(try actions.createAccount(&book, arena.allocator(), spec) == null);
    book.renew();
    try expect(book.replica.ledger.chart.find(spec.id) != null);

    store.lost = null;
    store.fails = error.Unreachable;
    try strings("server.unreachable", (try actions.createAccount(&book, arena.allocator(), other)).?.key);
}

test "a change in doubt is looked for in the next reading of the ledger" {
    var store: ledgers.MemoryLedgers = .{ .keeps = true, .lost = error.Unreachable };
    defer store.deinit();
    var book = try books.Book.attach(gpa, io, store.store(), @splat(9));
    defer book.close();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    store.unreadable = error.Unreachable;
    try strings("server.unreachable", (try actions.createAccount(&book, scratch, spec)).?.key);
    book.renew();
    store.unreadable = null;
    try strings("ledger.write.saved", (try actions.createAccount(&book, scratch, other)).?.key);
    book.renew();
    try expect(book.replica.ledger.chart.find(spec.id) != null);
    try equal(1, store.kept);

    // Not kept: the next one is only to be asked again.
    store.lost = null;
    store.fails = error.Unreachable;
    store.unreadable = error.Unreachable;
    try strings("server.unreachable", (try actions.createAccount(&book, scratch, other)).?.key);
    book.renew();
    store.unreadable = null;
    try strings("ledger.write.again", (try actions.createAccount(&book, scratch, other)).?.key);
}

test "on the runner, a change kept whose answer did not come is done, now or at the next reading" {
    var store: ledgers.MemoryLedgers = .{ .keeps = true, .lost = error.Unreachable };
    defer store.deinit();

    var runner: runners.Runner = .{ .gpa = gpa, .io = io };
    defer runner.deinit();
    var book = try books.Book.attach(gpa, io, store.store(), @splat(9));
    defer book.close();
    book.runner = &runner;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();

    try expect(try actions.createAccount(&book, scratch, spec) == null);
    while (runner.step()) {}
    _ = runner.drain();
    try expect(book.take(book.sent).?.refusal == null);
    book.renew();

    store.unreadable = error.Unreachable;
    try expect(try actions.createAccount(&book, scratch, other) == null);
    while (runner.step()) {}
    _ = runner.drain();
    try strings("server.unreachable", book.take(book.sent).?.refusal.?.key);
    store.unreadable = null;
    try expect(try actions.createAccount(&book, scratch, other) == null);
    while (runner.step()) {}
    _ = runner.drain();
    try strings("ledger.write.saved", book.take(book.sent).?.refusal.?.key);
}

test "a change refused to this user is not in doubt" {
    var store: ledgers.MemoryLedgers = .{ .fails = error.Denied };
    var book = try books.Book.attach(gpa, io, store.store(), @splat(9));
    defer book.close();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    store.unreadable = error.Unreachable;
    try strings("ledger.write.denied", (try actions.createAccount(&book, arena.allocator(), spec)).?.key);
    book.renew();
    store.unreadable = null;
    try strings("ledger.write.again", (try actions.createAccount(&book, arena.allocator(), spec)).?.key);
}

test "with no memory to compare, the change on the runner is told as it failed" {
    var failing: std.testing.FailingAllocator = .init(gpa, .{});
    var store: ledgers.MemoryLedgers = .{ .keeps = true, .lost = error.Unreachable };
    defer store.deinit();
    var runner: runners.Runner = .{ .gpa = gpa, .io = io };
    defer runner.deinit();
    var book = try books.Book.attach(failing.allocator(), io, store.store(), @splat(9));
    defer book.close();
    book.runner = &runner;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();

    // Read, and not compared.
    try expect(try actions.createAccount(&book, scratch, spec) == null);
    while (runner.step()) {}
    failing.fail_index = failing.alloc_index;
    _ = runner.drain();
    failing.fail_index = std.math.maxInt(usize);
    try strings("server.unreachable", book.take(book.sent).?.refusal.?.key);
    book.renew();

    // Not read, and the doubt not kept.
    store.unreadable = error.Unreachable;
    try expect(try actions.createAccount(&book, scratch, other) == null);
    while (runner.step()) {}
    failing.fail_index = failing.alloc_index;
    _ = runner.drain();
    failing.fail_index = std.math.maxInt(usize);
    try strings("server.unreachable", book.take(book.sent).?.refusal.?.key);

    // The doubt kept, and not compared at the next reading.
    store.unreadable = null;
    try expect(try actions.createAccount(&book, scratch, other) == null);
    while (runner.step()) {}
    _ = runner.drain();
    book.renew();
    store.unreadable = error.Unreachable;
    const third: chart_edit.CreateSpec = .{ .id = @splat(22), .name = "Reserva", .parent = ledgers.roots[0], .type = .bank };
    try expect(try actions.createAccount(&book, scratch, third) == null);
    while (runner.step()) {}
    _ = runner.drain();
    _ = book.take(book.sent);
    store.unreadable = null;
    try expect(try actions.createAccount(&book, scratch, third) == null);
    while (runner.step()) {}
    failing.fail_index = failing.alloc_index;
    _ = runner.drain();
    failing.fail_index = std.math.maxInt(usize);
    try strings("ledger.write.again", book.take(book.sent).?.refusal.?.key);
}

test "a change is in a ledger when writing it again changes nothing, deletions and closings included" {
    var store: ledgers.MemoryLedgers = .{ .keeps = true, .lost = error.Unreachable };
    defer store.deinit();
    var book = try books.Book.attach(gpa, io, store.store(), @splat(9));
    defer book.close();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();

    try expect(try actions.createAccount(&book, scratch, spec) == null);
    book.renew();
    try expect(try actions.createAccount(&book, scratch, other) == null);
    book.renew();
    try expect(try actions.deleteAccount(&book, scratch, .{ .account = other.id, .rebase = spec.id }) == null);
    book.renew();
    try expect(try actions.close(&book, scratch, .{ .year = 2026, .month = 1 }) == null);
    book.renew();
    try expect(book.replica.ledger.chart.find(other.id) == null);

    // Not kept, a deletion leaves what it would take out, and is said to have failed.
    store.lost = null;
    store.fails = error.Unreachable;
    try strings("server.unreachable", (try actions.deleteAccount(&book, scratch, .{ .account = spec.id, .rebase = ledgers.roots[0] })).?.key);
}
