//! What would hold the window on this device: the journal is written and the file to import read on the runner.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;
const strings = std.testing.expectEqualStrings;

const runners = @import("infrastructure/ui/shell.zig").runner;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

const read_button = desks.content.child("screen").child("file").child("read");

test "a change of the book of this device is written to the journal on the runner, and applied when it is on disk" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    var runner: runners.Runner = .{ .gpa = gpa, .io = io };
    defer runner.deinit();

    const books = @import("infrastructure/ui/shell.zig").book;
    var book = try books.Book.open(gpa, io, tmp.dir, scratch, @splat(9), @splat(8));
    book.runner = &runner;
    const roots = try book.ledger().chart.rootIds(scratch);

    const chart_edit = @import("domain/ledger.zig").chart.edit;
    const spec: chart_edit.CreateSpec = .{ .id = @splat(20), .name = "Banco", .type = .bank, .parent = roots[0] };

    const actions = @import("infrastructure/ui/shell.zig").actions;
    try expect(try actions.createAccount(&book, scratch, spec) == null);
    try expect(book.writing() and book.ledger().chart.find(spec.id) == null);
    try strings("ledger.write.busy", (try actions.createAccount(&book, scratch, spec)).?.key);
    try expect(runner.step());
    try expect(runner.drain());
    try expect(book.take(book.sent).?.refusal == null);
    book.renew();
    try expect(book.ledger().chart.find(spec.id) != null);

    const writing = @import("infrastructure/persistence/journal/journal.zig");
    // What the disk refuses is said, and the ledger stays as it was.
    defer writing.forced_failures = 0;
    writing.forced_failures = 1;
    var other = spec;
    other.id = @splat(21);
    other.name = "Caixa";
    try expect(try actions.createAccount(&book, scratch, other) == null);
    while (runner.step()) {}
    _ = runner.drain();
    try strings("ledger.write.disk", book.take(book.sent).?.refusal.?.key);
    book.renew();
    try expect(book.ledger().chart.find(other.id) == null);

    // The example goes as one change, and no other while it is on its way.
    const sample = @import("infrastructure/ui/shell/sample.zig");
    const today: @import("commons/time.zig").date.Date = .{ .year = 2026, .month = 12, .day = 24 };
    try sample.fill(&book, scratch, today);
    try std.testing.expectError(error.Refused, sample.fill(&book, scratch, today));
    while (runner.step()) {}
    _ = runner.drain();
    book.renew();
    const written = book.ledger().transactions.all().len;
    try expect(written > 0);
    book.close();

    var again = try books.Book.open(gpa, io, tmp.dir, scratch, @splat(9), @splat(8));
    defer again.close();
    try expect(again.ledger().chart.find(spec.id) != null);
    try equal(written, again.ledger().transactions.all().len);
}

test "a file is read on the runner, once however much it is asked, and no memory for it is told" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    var runner: runners.Runner = .{ .gpa = gpa, .io = io };
    defer runner.deinit();
    try desk.example(.importing);
    desk.application.book.?.runner = &runner;
    const importing = &desk.application.screens.importing;
    try desk.draw();
    try desk.draw();

    try importing.path.set("module/dracma/src/test/fixtures/flash-statement-2026-10.csv");
    try desk.click(read_button);
    try desk.click(read_button);
    try expect(runner.step());
    try expect(!runner.step());
    try expect(runner.drain());
    try desk.draw();
    try expect(importing.read != null);

    // Without memory to read it, whatever runs out first, the screen keeps nothing.
    var failed: usize = 0;
    for (0..48) |at| {
        importing.forget();
        try desk.draw();
        try desk.draw();
        try importing.path.set("module/dracma/src/test/fixtures/flash-statement-2026-10.csv");
        // No block grows in place: whether it can depends on the layout of the memory, and with it how many are asked for.
        var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = at, .resize_fail_index = 0 });
        importing.reading.gpa = failing.allocator();
        desk.click(read_button) catch {
            importing.reading.drop();
            importing.reading.gpa = gpa;
            continue;
        };
        while (runner.step()) {}
        _ = runner.drain();
        desk.draw() catch {
            failed += 1;
        };
        importing.reading.drop();
        importing.reading.gpa = gpa;
    }
    try expect(failed > 0);
}
