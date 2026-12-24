const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const money = @import("domain/shared/money.zig");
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
    try expect(desk.rect(grid.child("body").child("names").at(1)).w == 0);
}

test "a click on a value marks it and opens the panel at the right: the path of the account and its transactions" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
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

test "the bar of the panel: a click on it moves the transactions, the wheel too" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    try desk.click(cells.at(4).at(12));
    const track = desk.rect(bar);
    const x = track.x + 1;
    const y = track.y + track.h - 1;
    try desk.event(.{ .pointer_motion = .{ .x = x, .y = y } });
    try desk.event(.{ .button = .{ .button = .left, .pressed = true, .x = x, .y = y, .modifiers = .{} } });
    try desk.draw();
    try desk.draw();
    try expect(state(&desk).lines.offset > 0);
    try desk.event(.{ .button = .{ .button = .left, .pressed = false, .x = x, .y = y, .modifiers = .{} } });
    try desk.event(.{ .pointer_motion = .{ .x = track.x - 40, .y = track.y + 20 } });
    try desk.event(.{ .scroll = .{ .dx = 0, .dy = -64 * 5000 } });
    try desk.draw();
    try equal(@as(i32, 0), state(&desk).lines.offset);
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

test "the panel's title is the path of the account from its root; its caption says what the value is" {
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
    const chart = context.chart();
    var deep = false;
    for (chart.accounts.values()) |account| {
        deep = deep or context.depth(account.id) > 1;
        const path = try evolutions.pathOf(&context, account.id);
        try equal(@as(usize, context.depth(account.id)), std.mem.count(u8, path, " › "));
        try expect(std.mem.endsWith(u8, path, context.name(account.id)));
    }
    try expect(deep);
    var values: [12]money.Money = @splat(.of(100));
    const row: @import("domain/reporting/evolution.zig").Row = .{ .account = @splat(0), .values = &values, .total = .of(1200) };
    const window: evolutions.Window = .{ .first = 0, .end = 2 };
    try std.testing.expectEqualStrings("Ago/26 · 1 lançamento · 1,00", try evolutions.captionOf(&context, row, window, 7, 1));
    try std.testing.expectEqualStrings("Total de 2026 · 3 lançamentos · 12,00", try evolutions.captionOf(&context, row, window, 12, 3));
    try std.testing.expectEqualStrings("Média de 2026 · 0 lançamentos · 1,00", try evolutions.captionOf(&context, row, window, 13, 0));
}

test "a month against the average: bad above 25%, good below 15%" {
    const themes = @import("infrastructure/ui/toolkit/theme.zig");
    const theme = themes.light;
    try equal(theme.palette.negative_tint, evolutions.tintOf(&theme, .of(130), .of(100)).?);
    try equal(theme.palette.positive_tint, evolutions.tintOf(&theme, .of(80), .of(100)).?);
    const most = std.math.maxInt(i64);
    try equal(theme.palette.negative_tint, evolutions.tintOf(&theme, .of(most), .of(most / 2)).?);
    try equal(@as(?@import("infrastructure/ui/toolkit/ui.zig").Color, null), evolutions.tintOf(&theme, .of(100), .of(100)));
    try equal(@as(?@import("infrastructure/ui/toolkit/ui.zig").Color, null), evolutions.tintOf(&theme, .of(100), money.Money.zero));
    try equal(@as(?@import("infrastructure/ui/toolkit/ui.zig").Color, null), evolutions.tintOf(&theme, money.Money.zero, .of(100)));
}

test "the average is of the months from the first with movement; none gives zero" {
    var values = [_]money.Money{ .zero, .of(100), .of(200), .of(900) };
    const row: @import("domain/reporting/evolution.zig").Row = .{ .account = @splat(0), .values = &values };
    try equal(@as(i64, 150), (evolutions.Window{ .first = 1, .end = 3 }).average(row).cents);
    try equal(@as(i64, 0), (evolutions.Window{ .first = 3, .end = 3 }).average(row).cents);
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
    const actions = @import("infrastructure/ui/shell/actions.zig");
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    const report = &state(&desk).computed.value;
    try equal(@as(u16, 12), report.elapsed);
    // No report of these says 0 months gone by: a 0 still there was not computed again.
    report.elapsed = 0;
    try desk.event(.{ .pointer_motion = .{ .x = 600, .y = 400 } });
    try desk.draw();
    try equal(@as(u16, 0), report.elapsed);

    const book = &desk.application.book.?;
    const first = book.ledger().transactions.all()[0].id;
    try expect(try actions.deleteTransaction(book, desk.keep.allocator(), first) == null);
    try desk.draw();
    try equal(@as(u16, 12), report.elapsed);

    report.elapsed = 0;
    desk.application.shell.period.year = 2025;
    try desk.draw();
    try equal(@as(u16, 12), report.elapsed);
    try equal(@as(u16, 2025), report.months[0].year);

    desk.application.shell.period.year = 2026;
    desk.application.today = .{ .year = 2026, .month = 3, .day = 1 };
    try desk.draw();
    try equal(@as(u16, 3), report.elapsed);
    desk.application.today = .{ .year = 2026, .month = 4, .day = 1 };
    try desk.draw();
    try equal(@as(u16, 4), report.elapsed);
}
