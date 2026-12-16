const std = @import("std");
const desks = @import("support/desk.zig");
const fake = @import("support/fake.zig");
const money = @import("domain/money.zig");
const evolutions = @import("app/screens/evolution.zig");

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const Desk = desks.Desk;

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const screen = desks.content.child("screen");
const grid = screen.child("grid");
const memory = desks.content.child("memory");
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
    try desk.click(memory.child("card").child("actions").child("close"));
    try desk.click(desks.tools.child("find").child("search"));
    try desk.write("Moradia");
    try expect(desk.rect(grid.child("body").child("names").at(0)).w > 0);
    try expect(desk.rect(grid.child("body").child("names").at(1)).w == 0);
}

test "a click on a value opens its memória de cálculo: a month and its entries, the total and the average" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    try desk.click(cells.at(4).at(11));
    try equal(@as(usize, 11), state(&desk).memory.?.column);
    try expect(desk.rect(memory.child("card").child("body").child("lines").child("entries")).w > 0);
    try desk.check("evolution_memory", canvas.surface());
    try desk.click(memory.child("card").child("actions").child("close"));
    try expect(state(&desk).memory == null);
    try desk.click(cells.at(4).at(12));
    try expect(desk.rect(memory.child("card").child("body").child("figures").at(12)).w > 0);
    try desk.key(.escape);
    try expect(state(&desk).memory == null);
    try desk.click(cells.at(4).at(13));
    try expect(desk.rect(memory.child("card").child("body").child("figures").at(0)).w > 0);
    try desk.check("evolution_average", canvas.surface());
}

test "the memória de cálculo of a year with nothing: no entries, an average of no month" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    desk.application.shell.period = .{ .year = 2020, .month = 1 };
    try desk.draw();
    try desk.draw();
    try desk.click(cells.at(4).at(13));
    try expect(desk.rect(memory.child("card").child("body").child("lines").child("none")).w > 0);
}

test "a month against the average: bad above 25%, good below 15%" {
    const themes = @import("ui/theme.zig");
    const theme = themes.light;
    try equal(theme.palette.negative_tint, evolutions.tintOf(&theme, .of(130), .of(100)).?);
    try equal(theme.palette.positive_tint, evolutions.tintOf(&theme, .of(80), .of(100)).?);
    try equal(@as(?@import("ui/ui.zig").Color, null), evolutions.tintOf(&theme, .of(100), .of(100)));
    try equal(@as(?@import("ui/ui.zig").Color, null), evolutions.tintOf(&theme, .of(100), money.Money.zero));
    try equal(@as(?@import("ui/ui.zig").Color, null), evolutions.tintOf(&theme, money.Money.zero, .of(100)));
}

test "the average is of the months from the first with movement; none gives zero" {
    var values = [_]money.Money{ .zero, .of(100), .of(200), .of(900) };
    const row: @import("domain/report/evolution.zig").Row = .{ .account = @splat(0), .values = &values };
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
