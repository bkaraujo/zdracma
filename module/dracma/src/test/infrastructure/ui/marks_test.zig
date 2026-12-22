const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const uis = @import("infrastructure/ui/toolkit/ui.zig");
const fake = @import("support/fake.zig");
const screens = @import("support/screen.zig");
const Screen = screens.Screen;

var canvas: fake.Canvas(420, 360, 420) = .{};

const page = uis.Id.root.child("page");

/// Cards with and without a note, the badges in every tone, a chip, a dot and the menu's items.
fn marks(screen: *Screen, on: *bool, chosen: *usize) !bool {
    try screen.begin();
    const ui = &screen.ui;
    const theme = &screen.theme;
    _ = try ui.open(.{ .name = "page" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .padding = .all(12), .gap = 10 });
    try ui.paint(.{ .fill = .{ .color = theme.palette.background } });
    _ = try ui.open(.{ .name = "stats" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = 10 });

    const cards = @import("infrastructure/ui/widgets/card.zig");
    try cards.stat(ui, theme, .{ .name = "in" }, .{ .label = "Entradas", .value = "8.500,00", .color = theme.palette.positive });
    try cards.stat(ui, theme, .{ .name = "out" }, .{ .label = "Saídas", .value = "-6.120,00", .note = "72,00% do orçado" });
    try ui.close();
    _ = try ui.open(.{ .name = "badges" }, .{ .axis = .row, .gap = 6, .cross = .center });

    const badges = @import("infrastructure/ui/widgets/badge.zig");
    for (std.enums.values(badges.Tone), 0..) |tone, index| try badges.badge(ui, theme, .{ .index = index }, @tagName(tone), tone);

    const themes = @import("infrastructure/ui/toolkit/theme.zig");
    try badges.dot(ui, .{ .name = "dot" }, themes.series[0]);
    try ui.close();
    const turned = try badges.chip(ui, theme, .{ .name = "chip" }, "Nubank", on);

    const navs = @import("infrastructure/ui/widgets/nav.zig");
    for ([_][]const u8{ "Extrato", "Parcelamentos" }, 0..) |text, index| {
        if (try navs.item(ui, theme, .{ .index = index }, text, chosen.* == index)) chosen.* = index;
    }
    try ui.close();
    _ = try screen.end();
    return turned;
}

test "the marks: cards, badges, a chip, a dot and the menu's items" {
    var screen: Screen = undefined;
    try screen.init(420, 360);
    defer screen.deinit();
    var on = false;
    var chosen: usize = 0;
    _ = try marks(&screen, &on, &chosen);
    try screen.press(screen.at(page.child("chip"), 6));
    try screen.release(screen.at(page.child("chip"), 6));
    try expect(try marks(&screen, &on, &chosen));
    try expect(on);
    try screen.press(screen.at(page.at(1), 6));
    try screen.release(screen.at(page.at(1), 6));
    _ = try marks(&screen, &on, &chosen);
    try equal(@as(usize, 1), chosen);
    try screen.key(.tab, .{});
    _ = try marks(&screen, &on, &chosen);
    try screen.key(.tab, .{});
    try expect(!try marks(&screen, &on, &chosen));
    try screen.check("marks", canvas.surface());
}
