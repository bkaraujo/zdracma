//! Tabs: one per label, the chosen one underlined. A click or Enter/Space chooses; with a tab focused, Left and Right
//! choose the one beside it.
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

/// True when `chosen` changed.
pub fn tabs(ui: *Ui, theme: *const themes.Theme, key: uis.Key, labels: []const []const u8, chosen: *usize) !bool {
    const bar = try ui.open(key, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.small) });
    const before = chosen.*;
    for (labels, 0..) |text, index| try tab(ui, theme, .{ .text = text, .index = index, .count = labels.len }, chosen);
    try ui.close();
    if (chosen.* == before) return false;
    if (ui.focus == bar.at(before)) ui.focus = bar.at(chosen.*);
    return true;
}

const Tab = struct { text: []const u8, index: usize, count: usize };

fn tab(ui: *Ui, theme: *const themes.Theme, which: Tab, chosen: *usize) !void {
    const text = which.text;
    const index = which.index;
    const on = chosen.* == index;
    const style = themes.style(if (on) themes.bold else themes.regular, theme.sizes.body, ui.scale);
    const padding: uis.Insets = .symmetric(ui.px(theme.space.large), 0);
    const box: uis.Box = .{ .height = .{ .fixed = ui.px(theme.row) }, .padding = padding, .content = try ui.measure(text, style), .justify = .end };
    _ = try ui.open(.{ .index = index }, box);
    const state = try ui.interact(.{ .focusable = true });
    if (state.hovered and !on) try ui.paint(.{ .fill = .{ .color = theme.palette.hover, .radius = theme.radius } });

    const buttons = @import("infrastructure/ui/widgets/button.zig");
    if (state.focused) try ui.paint(.{ .border = .{ .color = theme.palette.focus, .width = buttons.ring(ui, 2), .radius = theme.radius } });
    try ui.paint(.{ .text = .{ .text = text, .style = style, .color = if (on) theme.palette.text else theme.palette.muted, .alignment = .center } });
    _ = try ui.leaf(.{ .name = "line" }, .{ .width = .{ .grow = 1 }, .height = .{ .fixed = ui.px(2) } });
    if (on) try ui.paint(.{ .fill = .{ .color = theme.palette.accent } });
    try ui.close();
    if (buttons.activated(ui, state)) chosen.* = index;
    if (state.focused) steer(ui, which, chosen);
}

/// Left and Right on the focused tab choose the one beside it.
fn steer(ui: *Ui, which: Tab, chosen: *usize) void {
    if (ui.input.take(.left, .{}) and which.index > 0) chosen.* = which.index - 1;
    if (ui.input.take(.right, .{}) and which.index + 1 < which.count) chosen.* = which.index + 1;
}
