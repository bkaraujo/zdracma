const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const money = @import("domain/shared.zig").money;
const evolutions = @import("infrastructure/ui/screens/form/evolution.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const screen = desks.content.child("screen");
const grid = screen.child("grid");
const detail = screen.child("detail");
const close = detail.child("head").child("close");
const entries = detail.child("entries");
const bar = entries.child("rows").child("bar").child("track");
const cells = grid.child("body").child("values");

fn state(desk: *Desk) *evolutions.Evolution {
    return &desk.application.screens.evolution;
}

/// The wheel over the grid's figures.
fn wheel(desk: *Desk, dx: i32, dy: i32) !void {
    const where = desk.rect(grid.child("body").child("values"));
    try desk.event(.{ .pointer_motion = .{ .x = where.x + 20, .y = where.y + 20 } });
    try desk.event(.{ .scroll = .{ .dx = dx * 64, .dy = dy * 64 } });
    try desk.draw();
}

test "evolution: only the table, every account month by month; scrolled both ways and searched" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    try desk.check("evolution", canvas.surface());
    try desk.unfold();
    try expect(desk.rect(screen.child("groups")).w == 0);
    try expect(desk.rect(grid.child("track")).w > 0);
    try wheel(&desk, 400, 300);
    try expect(state(&desk).scroll.left > 0 and state(&desk).scroll.top > 0);
    try wheel(&desk, -5000, -5000);
    try equal(@as(i32, 0), state(&desk).scroll.left);
    try desk.click(grid.child("track"));
    try desk.click(grid.child("body").child("values").at(0).at(0));
    try desk.click(close);
    try desk.click(desks.tools.child("find").child("search"));
    try desk.write("Moradia");
    try expect(desk.rect(grid.child("body").child("names").at(0)).w > 0);
    // The result stays under what the search finds.
    try expect(desk.rect(grid.child("body").child("names").at(1)).w > 0);
    try expect(desk.rect(grid.child("body").child("names").at(2)).w == 0);
}

test "a click on a value marks it and opens the panel at the right: the path of the account and its transactions" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    try desk.unfold();
    try equal(@as(i32, 0), desk.rect(detail).w);
    try desk.click(cells.at(6).at(11));
    try equal(@as(usize, 11), state(&desk).memory.?.column);
    try expect(desk.rect(entries.child("rows").child("rows").at(0)).w > 0);
    const shown = desk.rect(grid);
    const chosen = desk.rect(cells.at(6).at(11));
    try expect(chosen.x + chosen.w <= shown.x + shown.w);
    try expect(desk.rect(bar).w > 0);
    try desk.check("evolution_memory", canvas.surface());
    try desk.click(close);
    try expect(state(&desk).memory == null);
    try equal(@as(i32, 0), desk.rect(detail).w);
    try desk.click(cells.at(4).at(12));
    try expect(desk.rect(bar).w > 0);
    try wheel(&desk, 400, 0);
    try desk.click(cells.at(4).at(13));
    try equal(@as(usize, 13), state(&desk).memory.?.column);
    try expect(desk.rect(entries).w > 0);
    try desk.check("evolution_average", canvas.surface());
}

test "a click on a transaction of the panel opens its drawer, and deleting it there takes it off the list" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    try desk.unfold();
    const screens = &desk.application.screens;
    const listed = &state(&desk).listed;
    try expect(screens.wake(.evolution, 0) == null);
    try desk.click(cells.at(4).at(12));
    try desk.click(entries.child("rows").child("rows").at(0).at(1));
    const shown = listed.drawer.shown orelse return error.NotShown;
    try expect(screens.wake(.evolution, desk.now) != null);

    const drawers = @import("infrastructure/ui/screens/dialog/statement_drawer.zig");
    const uis = @import("infrastructure/ui/toolkit.zig").ui;
    try desk.draw();
    try desk.wait(drawers.coming + 40);
    try desk.draw();
    try desk.draw();
    try expect(desk.rect(uis.Id.root.child("drawer").child("panel")).w > 0);
    listed.removal.ask(shown);
    try desk.draw();
    try desk.click(uis.Id.root.child("removal").child("card").child("actions").child("delete"));
    try expect(!listed.removal.open());
    try expect(desk.application.book.?.ledger().transactions.find(shown) == null);
}

test "the bar of the panel: a click on it moves the transactions, the wheel too" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    try desk.unfold();
    try desk.click(cells.at(4).at(12));
    const track = desk.rect(bar);
    const x = track.x + 1;
    const y = track.y + track.h - 1;
    try desk.event(.{ .pointer_motion = .{ .x = x, .y = y } });
    try desk.event(.{ .button = .{ .button = .left, .pressed = true, .x = x, .y = y, .modifiers = .{} } });
    try desk.draw();
    try desk.draw();
    try expect(state(&desk).listed.scroll.offset > 0);
    try desk.event(.{ .button = .{ .button = .left, .pressed = false, .x = x, .y = y, .modifiers = .{} } });
    try desk.event(.{ .pointer_motion = .{ .x = track.x - 40, .y = track.y + 20 } });
    try desk.event(.{ .scroll = .{ .dx = 0, .dy = -64 * 5000 } });
    try desk.draw();
    try equal(@as(i32, 0), state(&desk).listed.scroll.offset);
}

test "the panel of a year with nothing: no transactions, an average of no month" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    desk.application.shell.period = .{ .year = 2020, .month = 1 };
    try desk.draw();
    try desk.draw();
    try desk.click(cells.at(4).at(13));
    try expect(desk.rect(detail.child("none")).w > 0);
}

test "the panel's caption says what the value is" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const context: @import("infrastructure/ui/screens/context.zig").Context = .{
        .book = &desk.application.book.?,
        .scratch = arena.allocator(),
        .period = .{ .year = 2026, .month = 3 },
        .today = desk.application.today,
    };
    try std.testing.expectEqualStrings("Ago/26 · 1 lançamento · 1,00", try evolutions.captionOf(&context, 7, 1, .of(100)));
    try std.testing.expectEqualStrings("Total de 2026 · 3 lançamentos · 12,00", try evolutions.captionOf(&context, 12, 3, .of(1200)));
    try std.testing.expectEqualStrings("Média de 2026 · 0 lançamentos · 1,00", try evolutions.captionOf(&context, 13, 0, .of(100)));
}

test "a month against the average: bad when high, good when low" {
    const themes = @import("infrastructure/ui/toolkit.zig").theme;
    const theme = themes.light;
    try equal(theme.palette.negative_tint, evolutions.tintOf(&theme, .high).?);
    try equal(theme.palette.positive_tint, evolutions.tintOf(&theme, .low).?);
    try equal(@as(?@import("infrastructure/ui/toolkit.zig").ui.Color, null), evolutions.tintOf(&theme, .none));
}

test "evolution of a year with nothing: no window, no average" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    desk.application.shell.period = .{ .year = 2020, .month = 1 };
    try desk.draw();
    try desk.draw();
    try expect(desk.rect(grid).w > 0);
}

test "the report is kept while nothing changes, and computed again when the book, the year or the day does" {
    const actions = @import("infrastructure/ui/shell.zig").actions;
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    const report = &state(&desk).report.value;
    try equal(@as(u16, 2026), report.evolution.year);
    // No report of these is of the year 0: a 0 still there was not computed again.
    report.evolution.year = 0;
    try desk.event(.{ .pointer_motion = .{ .x = 600, .y = 400 } });
    try desk.draw();
    try equal(@as(u16, 0), report.evolution.year);

    const book = &desk.application.book.?;
    const first = book.ledger().transactions.all()[0].id;
    try expect(try actions.deleteTransaction(book, desk.keep.allocator(), first) == null);
    try desk.draw();
    try equal(@as(u16, 2026), report.evolution.year);

    desk.application.shell.period.year = 2025;
    try desk.draw();
    try equal(@as(u16, 2025), report.evolution.year);

    desk.application.shell.period.year = 2026;
    try desk.draw();
    report.evolution.year = 0;
    desk.application.today = .{ .year = 2026, .month = 4, .day = 1 };
    try desk.draw();
    try equal(@as(u16, 2026), report.evolution.year);
}
