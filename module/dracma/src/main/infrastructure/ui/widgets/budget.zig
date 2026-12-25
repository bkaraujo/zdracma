//! How much of a budget is spent: a name, `R$ gasto de R$ limite`, and a bar that turns to the warning color from 80%
//! and to the negative one past the limit.
const std = @import("std");

const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

/// Amounts in cents.
pub const Amounts = struct { spent: i64, limit: i64 };

/// The bar's fill, 0 to 1, and its color.
pub fn level(theme: *const themes.Theme, amounts: Amounts) struct { f32, uis.Color } {
    if (amounts.limit <= 0) return .{ 1, if (amounts.spent > 0) theme.palette.negative else theme.palette.positive };
    const ratio = @as(f32, @floatFromInt(@max(amounts.spent, 0))) / @as(f32, @floatFromInt(amounts.limit));
    const color = if (ratio > 1) theme.palette.negative else if (ratio >= 0.8) theme.palette.warning else theme.palette.positive;
    return .{ @min(ratio, 1), color };
}

pub fn budget(ui: *Ui, theme: *const themes.Theme, key: uis.Key, name: []const u8, amounts: Amounts) !void {
    _ = try ui.open(key, .{ .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
    _ = try ui.open(.{ .name = "top" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });

    const texts = @import("infrastructure/ui/widgets/text.zig");
    try texts.label(ui, theme, .{ .name = "name" }, name, .{ .width = .{ .grow = 1 } });

    const moneys = @import("infrastructure/ui/widgets/money.zig");
    var spent: moneys.Buffer = undefined;
    var limit: moneys.Buffer = undefined;

    const i18n = @import("commons/i18n.zig");
    const messages = @import("domain/shared/messages.zig");
    const args = [_]i18n.Arg{
        .{ .name = "symbol", .value = .{ .text = messages.text("format.currency.symbol") } },
        .{ .name = "spent", .value = .{ .text = moneys.format(&spent, amounts.spent) } },
        .{ .name = "limit", .value = .{ .text = moneys.format(&limit, amounts.limit) } },
    };
    const text = try messages.fill(ui.scratch, "widgets.budget.amounts", &args);
    try texts.label(ui, theme, .{ .name = "amounts" }, text, .{ .kind = .muted });
    try ui.close();
    const height = @max(ui.px(8), 1);
    _ = try ui.leaf(.{ .name = "bar" }, .{ .width = .{ .grow = 1 }, .height = .{ .fixed = height } });
    const radius: u16 = @intCast(@divFloor(height, 2));
    try ui.paint(.{ .fill = .{ .color = theme.palette.pressed, .radius = radius } });
    const filled = level(theme, amounts);
    const span: uis.Span = .{ .left = 0, .top = 0, .right = filled[0], .bottom = 1 };
    if (filled[0] > 0) try ui.paint(.{ .patch = .{ .span = span, .color = filled[1], .radius = radius } });
    try ui.close();
}
