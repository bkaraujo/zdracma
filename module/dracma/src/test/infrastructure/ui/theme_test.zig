const std = @import("std");
const equal = std.testing.expectEqual;
const gpa = std.testing.allocator;

const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const fake = @import("support/fake.zig");

test "each scheme has its theme; the two share spaces, sizes and the screen's frame" {
    try equal(&themes.light, themes.of(.light));
    try equal(&themes.dark, themes.of(.dark));
    try equal(themes.light.layout, themes.dark.layout);
    try equal(@as(i32, 220), themes.dark.layout.sidebar);
}

test "the scale of a font size: the body's keeps the window's, the others go with it" {
    try equal(@as(u16, 120), themes.scaled(120, 14));
    try equal(@as(u16, 240), themes.scaled(240, 14));
    try equal(@as(u16, 180), themes.scaled(120, 21));
    try equal(@as(u16, 86), themes.scaled(120, 10));
}

var canvas: fake.Canvas(360, 440, 360) = .{};

test "the dark theme: a field, a box, buttons, a budget and bars" {
    const screens = @import("support/screen.zig");
    const Screen = screens.Screen;
    var screen: Screen = undefined;
    try screen.init(360, 440);
    defer screen.deinit();
    screen.theme = themes.dark;

    const editors = @import("infrastructure/ui/widgets/editor.zig");
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    try editor.set("Mercado");
    var checked = true;
    try screen.begin();
    const ui = &screen.ui;
    const theme = &screen.theme;
    _ = try ui.open(.{ .name = "page" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .padding = .all(12), .gap = 10 });
    try ui.paint(.{ .fill = .{ .color = theme.palette.background } });

    const fields = @import("infrastructure/ui/widgets/field.zig");
    _ = try fields.field(ui, theme, .{ .name = "field" }, &editor, .{});

    const buttons = @import("infrastructure/ui/widgets/button.zig");
    _ = try buttons.checkbox(ui, theme, .{ .name = "box" }, &checked, "Conciliado");
    _ = try ui.open(.{ .name = "actions" }, .{ .axis = .row, .gap = 8 });
    _ = try buttons.button(ui, theme, .{ .name = "save" }, "Salvar", .{ .kind = .primary });
    _ = try buttons.button(ui, theme, .{ .name = "cancel" }, "Cancelar", .{});
    _ = try buttons.button(ui, theme, .{ .name = "more" }, "Mais", .{ .kind = .quiet });
    try ui.close();

    const budgets = @import("infrastructure/ui/widgets/budget.zig");
    try budgets.budget(ui, theme, .{ .name = "budget" }, "Transporte", .{ .spent = 41_500, .limit = 50_000 });

    const charts = @import("infrastructure/ui/widgets/chart.zig");
    try charts.bars(ui, theme, .{ .name = "bars" }, &.{ "Out", "Nov", "Dez" }, &.{ 2100, -150, 950 }, null);
    try ui.close();
    _ = try screen.end();
    try screen.check("theme_dark", canvas.surface());
}
