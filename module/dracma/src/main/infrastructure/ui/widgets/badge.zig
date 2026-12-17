//! Small marks: a badge in a tone (a state: Planejado, Inativa), a chip that turns on and off (a filter), and a
//! colored dot (a category).
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const Color = uis.Color;
const texts = @import("infrastructure/ui/widgets/text.zig");

pub const Tone = enum { neutral, accent, positive, negative, warning };

/// Text and background of `tone`.
pub fn colors(theme: *const themes.Theme, tone: Tone) [2]Color {
    const p = theme.palette;
    return switch (tone) {
        .neutral => .{ p.muted, p.hover },
        .accent => .{ p.accent, p.accent_tint },
        .positive => .{ p.positive, p.positive_tint },
        .negative => .{ p.negative, p.negative_tint },
        .warning => .{ p.warning, p.warning_tint },
    };
}

pub fn badge(ui: *Ui, theme: *const themes.Theme, key: uis.Key, text: []const u8, tone: Tone) !void {
    const style = texts.styleOf(ui, theme, .tag);
    const padding: uis.Insets = .symmetric(ui.px(theme.space.medium), ui.px(2));
    _ = try ui.leaf(key, .{ .padding = padding, .content = try ui.measure(text, style) });
    const pair = colors(theme, tone);
    try ui.paint(.{ .fill = .{ .color = pair[1], .radius = 10 } });
    try ui.paint(.{ .text = .{ .text = text, .style = style, .color = pair[0], .alignment = .center } });
}

/// True when it was turned on or off.
pub fn chip(ui: *Ui, theme: *const themes.Theme, key: uis.Key, text: []const u8, on: *bool) !bool {
    const style = texts.styleOf(ui, theme, if (on.*) .strong else .body);
    const padding: uis.Insets = .symmetric(ui.px(theme.space.medium + theme.space.small), 0);
    const box: uis.Box = .{ .height = .{ .fixed = ui.px(28) }, .padding = padding, .content = try ui.measure(text, style) };
    _ = try ui.leaf(key, box);
    const state = try ui.interact(.{ .focusable = true });
    const p = theme.palette;

    const buttons = @import("infrastructure/ui/widgets/button.zig");
    try ui.paint(.{ .fill = .{ .color = if (on.*) p.accent_tint else buttons.shade(theme, state, p.surface), .radius = 14 } });
    try ui.paint(.{ .border = .{ .color = if (state.focused) p.focus else if (on.*) p.accent else p.border, .radius = 14 } });
    try ui.paint(.{ .text = .{ .text = text, .style = style, .color = if (on.*) p.accent else p.text, .alignment = .center } });
    if (!buttons.activated(ui, state)) return false;
    on.* = !on.*;
    return true;
}

/// A dot of 8 pixels.
pub fn dot(ui: *Ui, key: uis.Key, color: Color) !void {
    const size: uis.Size = .{ .fixed = ui.px(8) };
    _ = try ui.leaf(key, .{ .width = size, .height = size });
    try ui.paint(.{ .fill = .{ .color = color, .radius = @intCast(@max(ui.px(4), 1)) } });
}
