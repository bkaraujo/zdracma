const std = @import("std");
const equal = std.testing.expectEqual;

const shells = @import("infrastructure/ui/shell/shell.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

/// The example on `screen`, in a window twice as large at the scale of 200%.
fn doubled(desk: *Desk, screen: shells.Screen) !void {
    try desk.example(screen);
    desk.size = .{ 2 * desks.width, 2 * desks.height };
    desk.scale = 240;
    try desk.draw();
    try desk.draw();
}

/// `cell` begins and ends where the header of its column does, `wide` physical pixels in all.
fn under(desk: *Desk, header: uis.Id, cell: uis.Id, wide: i32) !void {
    try equal(wide, desk.rect(header).w);
    try equal(wide, desk.rect(cell).w);
}

fn columnOf(desk: *Desk, table: uis.Id, column: usize, wide: i32) !void {
    try under(desk, table.child("header").at(column), table.child("rows").child("rows").at(0).at(column), wide);
}

test "the fixed columns of a table follow the scale of the window, also where the screen draws the cell" {
    const screen = desks.content.child("screen");
    {
        var desk: Desk = undefined;
        try desk.init(true);
        defer desk.deinit();
        try doubled(&desk, .installments);
        try columnOf(&desk, screen.child("plans"), 1, 360);
        try columnOf(&desk, screen.child("plans"), 2, 400);
    }
    {
        var desk: Desk = undefined;
        try desk.init(true);
        defer desk.deinit();
        try doubled(&desk, .chart);
        try columnOf(&desk, screen.child("tree").child("accounts"), 2, 280);
    }
    {
        var desk: Desk = undefined;
        try desk.init(true);
        defer desk.deinit();
        try doubled(&desk, .statement);
        try columnOf(&desk, screen.child("columns").child("main").child("entries"), 3, 280);
        try columnOf(&desk, screen.child("columns").child("main").child("entries"), 4, 160);
    }
    {
        var desk: Desk = undefined;
        try desk.init(true);
        defer desk.deinit();
        try doubled(&desk, .projects);
        const items = screen.child("body").child("detail").child("by_item");
        try columnOf(&desk, items.child("items"), 2, 280);
        for ([_]i32{ 280, 280, 240 }, 2..) |wide, column| try equal(wide, desk.rect(items.child("total").at(column)).w);
    }
}
