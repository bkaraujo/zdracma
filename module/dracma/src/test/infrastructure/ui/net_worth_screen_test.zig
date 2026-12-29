const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const screen = desks.content.child("screen");
const main = screen.child("main");
const detail = screen.child("detail");
const values = main.child("grid").child("body").child("values");

test "net worth: the figures at today's month, the months in bars, every account and the assets' make-up at the side" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.net_worth);
    try desk.check("net_worth", canvas.surface());
    try expect(desk.rect(detail.at(0)).w > 0);
    try expect(desk.rect(main.child("grid").child("body").child("names").at(0)).w > 0);
    try desk.click(desks.tools.child("find").child("search"));
    try desk.write("zzz");
    try expect(desk.rect(main.child("grid").child("body").child("names").at(0)).w == 0);
    desk.application.shell.period = .{ .year = 2027, .month = 1 };
    try desk.draw();
    try desk.draw();
    try expect(desk.rect(main.child("figures").child("grown").child("note")).w > 0);
}

test "a click on a value shows its memória de cálculo in the panel at the side; Fechar goes back to the make-up" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.net_worth);
    try desk.click(values.at(0).at(11));
    try equal(@as(usize, 11), desk.application.screens.net_worth.memory.?.column);
    try expect(desk.rect(detail.child("entries")).w > 0);
    try desk.check("net_worth_memory", canvas.surface());
    try desk.click(values.at(0).at(12));
    try expect(desk.rect(detail.at(2)).w > 0);
    try desk.click(detail.child("head").child("close"));
    try expect(desk.application.screens.net_worth.memory == null);
    try expect(desk.rect(detail.at(0)).w > 0);
}

test "a click on a transaction of the memória opens its drawer" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.net_worth);
    const screens = &desk.application.screens;
    try expect(screens.wake(.net_worth, 0) == null);
    try desk.click(values.at(0).at(11));
    try desk.click(detail.child("entries").child("rows").child("rows").at(0).at(1));
    try expect(screens.net_worth.listed.drawer.shown != null);
    try expect(screens.wake(.net_worth, desk.now) != null);

    const drawers = @import("infrastructure/ui/screens/dialog/statement_drawer.zig");
    const uis = @import("infrastructure/ui/toolkit/ui.zig");
    try desk.draw();
    try desk.wait(drawers.coming + 40);
    try desk.draw();
    try desk.draw();
    try expect(desk.rect(uis.Id.root.child("drawer").child("panel")).w > 0);
}
