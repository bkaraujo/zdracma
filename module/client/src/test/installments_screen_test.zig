const std = @import("std");
const desks = @import("support/desk.zig");
const fake = @import("support/fake.zig");
const installments = @import("app/screens/installments.zig");

const equal = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const Desk = desks.Desk;

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const screen = desks.content.child("screen");
const rows = screen.child("plans").child("rows");

test "the installments of the month: totals, cards, the months ahead and each purchase; search and an empty month" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.installments);
    try desk.check("installments", canvas.surface());
    try expect(desk.rect(rows.at(3)).w > 0);
    try expect(desk.rect(screen.child("ahead").child("bars")).w > 0);
    try desk.click(desks.bar.child("find").child("search"));
    try desk.write("Notebook");
    try expect(desk.rect(rows.at(0)).w > 0 and desk.rect(rows.at(1)).w == 0);
    try desk.write("zzz");
    try expect(desk.rect(screen.child("none")).w > 0);
    desk.application.shell.period = .{ .year = 2030, .month = 1 };
    try desk.draw();
    try desk.draw();
    try expect(desk.rect(screen.child("figures").child("cards").child("none")).w > 0);
}

test "short month names" {
    const text = try installments.short(std.testing.allocator, .{ .year = 2027, .month = 3 });
    defer std.testing.allocator.free(text);
    try equal("Mar/27", text);
}
