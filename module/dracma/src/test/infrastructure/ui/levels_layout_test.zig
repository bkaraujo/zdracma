//! Opening or closing a level of a list moves nothing else (docs/LEIAUTE.md, section 4): the cards, the chart, the list,
//! its columns and the panel at the side stay where they were, at their sizes; only the rows change, and scroll inside.
const std = @import("std");
const equal = std.testing.expectEqualDeep;
const expect = std.testing.expect;

const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

const screen = desks.content.child("screen");
const main = screen.child("main");

/// In a window too low for the open list: opens the level and closes it, the `parts` still.
fn expectStill(shown: @import("infrastructure/ui/shell/shell.zig").Screen, toggle: uis.Id, parts: []const uis.Id) !void {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    desk.size = .{ 1280, 500 };
    try desk.example(shown);
    var before: [8]@TypeOf(desk.rect(screen)) = undefined;
    for (parts, before[0..parts.len]) |part, *rect| {
        rect.* = desk.rect(part);
        try expect(rect.w > 0 and rect.h > 0);
    }
    for (0..2) |_| {
        try desk.click(toggle);
        for (parts, before[0..parts.len]) |part, rect| try equal(rect, desk.rect(part));
    }
}

test "a level of Plano de contas opens and closes with the list and its columns still" {
    const list = screen.child("tree").child("accounts");
    const toggle = list.child("rows").child("rows").at(1).at(0).child("toggle");
    try expectStill(.chart, toggle, &.{ list, list.child("header"), list.child("header").at(1), list.child("header").at(2) });
}

test "a level of Patrimônio opens and closes with the cards, the chart, the grid and the panel still" {
    const grid = main.child("grid");
    const toggle = grid.child("body").child("names").at(1).child("toggle");
    const titles = grid.child("head").child("titles");
    const parts = [_]uis.Id{ main.child("figures"), main.child("worth"), grid, titles.at(0), titles.at(11), screen.child("detail") };
    try expectStill(.net_worth, toggle, &parts);
}

test "a level of Evolução opens and closes with the grid and its columns still" {
    const grid = screen.child("grid");
    const toggle = grid.child("body").child("names").at(1).child("toggle");
    const titles = grid.child("head").child("titles");
    try expectStill(.evolution, toggle, &.{ grid, grid.child("head"), titles.at(0), titles.at(11) });
}

test "a level of Orçamento opens and closes with the cards, the grid and its columns still" {
    const grid = screen.child("grid");
    const toggle = grid.child("body").child("names").at(1).child("toggle");
    const titles = grid.child("head").child("titles");
    try expectStill(.budget, toggle, &.{ screen.child("figures"), grid, grid.child("head"), titles.at(0), titles.at(11) });
}
