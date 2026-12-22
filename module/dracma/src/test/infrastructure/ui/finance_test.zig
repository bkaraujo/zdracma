const std = @import("std");
const equal = std.testing.expectEqual;

const uis = @import("infrastructure/ui/toolkit/ui.zig");
const budgets = @import("infrastructure/ui/widgets/budget.zig");
const charts = @import("infrastructure/ui/widgets/chart.zig");
const fake = @import("support/fake.zig");

test "a chart's scale holds zero and is never empty" {
    const empty: charts.Scale = .of(&.{});
    try equal(charts.Scale{ .low = 0, .high = 1 }, empty);
    const scale: charts.Scale = .of(&.{ &.{ 30, -10 }, &.{50} });
    try equal(charts.Scale{ .low = -10, .high = 50 }, scale);
    try equal(@as(f32, 0), scale.at(50));
    try equal(@as(f32, 1), scale.at(-10));
    try equal(charts.Scale{ .low = 90, .high = 210 }, scale.fitted(&.{ &.{ 100, 200 }, &.{150} }));
    try equal(scale, scale.fitted(&.{&.{7}}));
    try equal(empty, empty.fitted(&.{}));
}

test "a budget's bar fills to the share spent, in a color for how close it is to the limit" {
    const themes = @import("infrastructure/ui/toolkit/theme.zig");
    const theme = &themes.light;
    const p = theme.palette;
    try equal(.{ @as(f32, 0.5), p.positive }, budgets.level(theme, .{ .spent = 50, .limit = 100 }));
    try equal(.{ @as(f32, 0.8), p.warning }, budgets.level(theme, .{ .spent = 80, .limit = 100 }));
    try equal(.{ @as(f32, 1), p.negative }, budgets.level(theme, .{ .spent = 150, .limit = 100 }));
    try equal(.{ @as(f32, 0), p.positive }, budgets.level(theme, .{ .spent = -5, .limit = 100 }));
    try equal(.{ @as(f32, 1), p.negative }, budgets.level(theme, .{ .spent = 1, .limit = 0 }));
    try equal(.{ @as(f32, 1), p.positive }, budgets.level(theme, .{ .spent = 0, .limit = 0 }));
}

var canvas: fake.Canvas(480, 620, 480) = .{};

const months = [_][]const u8{ "Jul", "Ago", "Set", "Out" };

test "the money widgets: an amount, a date, budgets, bars and lines" {
    const screens = @import("support/screen.zig");
    const Screen = screens.Screen;
    var screen: Screen = undefined;
    try screen.init(480, 620);
    defer screen.deinit();
    var cents: i64 = -123_456;

    const pickers = @import("infrastructure/ui/widgets/picker.zig");
    var picker: pickers.Picker = .{};
    try screen.begin();
    const ui = &screen.ui;
    const theme = &screen.theme;
    _ = try ui.open(.{ .name = "page" }, .{ .width = .{ .grow = 1 }, .padding = .all(8), .gap = 8 });
    _ = try ui.open(.{ .name = "entry" }, .{ .axis = .row, .gap = 8 });

    const moneys = @import("infrastructure/ui/widgets/money.zig");
    _ = try moneys.money(ui, theme, .{ .name = "amount" }, &cents, .{ .width = .{ .fixed = 180 } });
    _ = try pickers.field(ui, theme, .{ .name = "date" }, .{ .year = 2026, .month = 12, .day = 15 }, &picker);
    try ui.close();
    try budgets.budget(ui, theme, .{ .name = "food" }, "Alimentação", .{ .spent = 61_000, .limit = 120_000 });
    try budgets.budget(ui, theme, .{ .name = "transport" }, "Transporte", .{ .spent = 41_500, .limit = 50_000 });
    try budgets.budget(ui, theme, .{ .name = "leisure" }, "Lazer", .{ .spent = 38_000, .limit = 30_000 });
    try budgets.budget(ui, theme, .{ .name = "travel" }, "Viagem", .{ .spent = 0, .limit = 30_000 });
    _ = try ui.open(.{ .name = "charts" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = 16 });
    try charts.bars(ui, theme, .{ .name = "balance" }, &months, &.{ 1200, -450, 800, 2100 }, null);
    try charts.bars(ui, theme, .{ .name = "count" }, &months, &.{ 3, 5, 2, 4 }, theme.palette.primary);
    try ui.close();
    const series = [_]charts.Series{
        .{ .name = "Receitas", .values = &.{ 8500, 8500, 9100, 8500 }, .color = theme.palette.positive },
        .{ .name = "Despesas", .values = &.{ 7300, 8950, 8300, 6400 }, .color = theme.palette.negative },
    };
    try charts.lines(ui, theme, .{ .name = "flow" }, &months, &series);
    try ui.close();
    _ = try screen.end();
    try screen.check("finance_widgets", canvas.surface());
}
