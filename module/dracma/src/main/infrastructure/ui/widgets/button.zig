//! Buttons and check boxes: a click, or Enter/Space while focused, acts.
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const Color = uis.Color;

pub const Kind = enum { primary, secondary, quiet };

/// `dense` is smaller, for the tools on a table's row.
pub const Options = struct { kind: Kind = .secondary, width: uis.Size = .fit, dense: bool = false };

/// True when it was pressed.
pub fn button(ui: *Ui, theme: *const themes.Theme, key: uis.Key, text: []const u8, options: Options) !bool {
    const style = themes.style(themes.regular, theme.sizes.body, ui.scale);
    const size = try ui.measure(text, style);
    const padding: uis.Insets = .symmetric(ui.px(if (options.dense) theme.space.medium else theme.space.large), 0);
    const height = if (options.dense) theme.row - 6 else theme.row;
    _ = try ui.leaf(key, .{ .width = options.width, .height = .{ .fixed = ui.px(height) }, .padding = padding, .content = size });
    const state = try ui.interact(.{ .focusable = true });
    const colors = paletteOf(theme, options.kind, state);
    if (colors[0].a > 0) try ui.paint(.{ .fill = .{ .color = colors[0], .radius = theme.radius } });
    if (options.kind == .secondary) try ui.paint(.{ .border = .{ .color = theme.palette.border, .width = ring(ui, 1), .radius = theme.radius } });
    if (state.focused) try ui.paint(.{ .border = .{ .color = theme.palette.focus, .width = ring(ui, 2), .radius = theme.radius } });
    try ui.paint(.{ .text = .{ .text = text, .style = style, .color = colors[1], .alignment = .center } });
    return activated(ui, state);
}

/// A click, or Enter or Space while it has the keyboard.
pub fn activated(ui: *Ui, state: uis.Interaction) bool {
    if (state.clicked) return true;
    if (!state.focused) return false;
    return ui.input.take(.enter, .{}) or ui.input.take(.space, .{});
}

/// The border, or the focus ring when it has the keyboard.
pub fn outline(ui: *Ui, theme: *const themes.Theme, focused: bool, radius: u16) !void {
    const color = if (focused) theme.palette.focus else theme.palette.border;
    try ui.paint(.{ .border = .{ .color = color, .width = ring(ui, if (focused) 2 else 1), .radius = radius } });
}

pub fn ring(ui: *const Ui, logical: i32) u16 {
    return @intCast(@max(ui.px(logical), 1));
}

/// Background and text.
fn paletteOf(theme: *const themes.Theme, kind: Kind, state: uis.Interaction) [2]Color {
    const p = theme.palette;
    const clear: Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
    return switch (kind) {
        .primary => .{ if (state.held) darker(p.primary) else p.primary, p.on_primary },
        .secondary => .{ shade(theme, state, p.surface), p.text },
        .quiet => .{ shade(theme, state, clear), p.accent },
    };
}

/// `rest`, or the color of the pointer over it or pressing it.
pub fn shade(theme: *const themes.Theme, state: uis.Interaction, rest: Color) Color {
    if (state.held) return theme.palette.pressed;
    if (state.hovered) return theme.palette.hover;
    return rest;
}

fn darker(color: Color) Color {
    return .{ .r = color.r -| 32, .g = color.g -| 32, .b = color.b -| 32, .a = color.a };
}

/// True when the user flipped it.
pub fn checkbox(ui: *Ui, theme: *const themes.Theme, key: uis.Key, checked: *bool, text: []const u8) !bool {
    const style = themes.style(themes.regular, theme.sizes.body, ui.scale);
    const side = ui.px(18);
    _ = try ui.open(key, .{ .axis = .row, .gap = ui.px(theme.space.medium), .cross = .center, .height = .{ .fixed = ui.px(theme.row) } });
    const state = try ui.interact(.{ .focusable = true });
    const flipped = activated(ui, state);
    if (flipped) checked.* = !checked.*;
    _ = try ui.open(.{ .name = "box" }, .{ .width = .{ .fixed = side }, .height = .{ .fixed = side }, .padding = .all(ui.px(5)) });
    const fill = if (checked.*) theme.palette.primary else shade(theme, state, theme.palette.surface);
    try ui.paint(.{ .fill = .{ .color = fill, .radius = 4 } });
    try outline(ui, theme, state.focused, 4);
    if (checked.*) {
        _ = try ui.leaf(.{ .name = "mark" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 } });
        try ui.paint(.{ .fill = .{ .color = theme.palette.on_primary, .radius = 2 } });
    }
    try ui.close();
    _ = try ui.leaf(.{ .name = "label" }, .{ .content = try ui.measure(text, style) });
    try ui.paint(.{ .text = .{ .text = text, .style = style, .color = theme.palette.text } });
    try ui.close();
    return flipped;
}
