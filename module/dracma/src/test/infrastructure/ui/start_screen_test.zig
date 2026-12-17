const std = @import("std");
const expect = std.testing.expect;
const strings = std.testing.expectEqualStrings;

const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const flow = desks.content.child("screen");

test "início: the flow of the last six months in bars; Saídas in a year, the values hidden" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.home);
    try desk.check("start", canvas.surface());
    try expect(desk.rect(flow.child("summary").child("legend").child("incoming")).w > 0);
    try desk.click(flow.child("head").at(2));
    try desk.click(flow.child("period").at(3));
    try desk.click(flow.child("head").child("eye"));
    try desk.check("start_outgoing", canvas.surface());
    try expect(desk.rect(flow.child("summary").child("legend").child("incoming")).w == 0);
    try desk.click(flow.child("head").at(1));
    try expect(desk.rect(flow.child("summary").child("legend").child("outgoing")).w == 0);
    try desk.click(flow.child("head").child("eye"));
    try desk.click(flow.child("period").at(1));
}

test "a month with nothing in or out still shows the flow, with empty bars" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.home);
    try desk.click(flow.child("period").at(0));
    desk.application.today = .{ .year = 2031, .month = 3, .day = 10 };
    try desk.draw();
    try desk.draw();
    try expect(desk.rect(flow.child("summary").child("figure")).w > 0);
    try expect(desk.rect(flow.child("summary").child("bars")).w > 0);
}

test "the caption of each tab and period" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const starts = @import("infrastructure/ui/screens/form/start.zig");
    try strings("Fluxo geral nos últimos 6 meses", try starts.captionOf(a, .all, .half));
    try strings("Entradas neste mês", try starts.captionOf(a, .incoming, .month));
    try strings("Saídas nos últimos 3 meses", try starts.captionOf(a, .outgoing, .quarter));
    try strings("Fluxo geral nos últimos 12 meses", try starts.captionOf(a, .all, .year));
}

test "the sign of the figure: in, out or nothing" {
    const starts = @import("infrastructure/ui/screens/form/start.zig");
    try strings("+", starts.signOf(.{ .cents = 1 }));
    try strings("-", starts.signOf(.{ .cents = -1 }));
    try strings("", starts.signOf(.{ .cents = 0 }));
}
