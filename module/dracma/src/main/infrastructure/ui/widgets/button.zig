//! Buttons, links and check boxes: a click, or Enter/Space while focused, acts.
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Color = uis.Color;
const Ui = uis.Ui;

/// `danger`: what deletes, in red.
pub const Kind = enum { primary, secondary, quiet, danger };

/// `dense` is smaller, for the tools on a table's row.
pub const Options = struct {
    kind: Kind = .secondary,
    width: uis.Size = .fit,
    dense: bool = false,
    /// What can't be done yet: drawn faded, it takes no click and no keyboard.
    off: bool = false,
};

/// True when it was pressed.
pub fn button(ui: *Ui, theme: *const themes.Theme, key: uis.Key, text: []const u8, options: Options) !bool {
    const style = themes.style(themes.regular, theme.sizes.body, ui.scale);
    const size = try ui.measure(text, style);
    const padding: uis.Insets = .symmetric(ui.px(if (options.dense) theme.space.medium else theme.space.large), 0);
    const height = if (options.dense) theme.row - 6 else theme.row;
    _ = try ui.leaf(key, .{ .width = options.width, .height = .{ .fixed = ui.px(height) }, .padding = padding, .content = size });
    if (options.off) {
        try ui.paint(.{ .border = .{ .color = theme.palette.border, .width = ring(ui, 1), .radius = theme.radius } });
        try ui.paint(.{ .text = .{ .text = text, .style = style, .color = theme.palette.muted, .alignment = .center } });
        return false;
    }
    const state = try ui.interact(.{ .focusable = true, .lead = if (options.kind == .primary or options.kind == .danger) .action else .none });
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
        .danger => .{ if (state.held) darker(p.negative) else p.negative, p.on_primary },
        .secondary => .{ shade(theme, state, p.surface), p.text },
        .quiet => .{ shade(theme, state, clear), p.accent },
    };
}

/// Text in the accent color, underlined, that acts as a button (a name that opens what it names).
pub fn link(ui: *Ui, theme: *const themes.Theme, key: uis.Key, text: []const u8) !bool {
    const style = themes.style(themes.regular, theme.sizes.caption, ui.scale);
    const size = try ui.measure(text, style);
    _ = try ui.leaf(key, .{ .content = .{ size[0], size[1] +| ui.px(3) } });
    return linked(ui, theme, text, style);
}

/// A `link` cut to the width of its parent, where it does not fit.
pub fn cutLink(ui: *Ui, theme: *const themes.Theme, key: uis.Key, text: []const u8) !bool {
    const style = themes.style(themes.regular, theme.sizes.caption, ui.scale);
    const size = try ui.measure(text, style);
    _ = try ui.open(key, .{ .axis = .row, .width = .{ .grow = 1 } });
    _ = try ui.leaf(.{ .name = "text" }, .{ .width = .{ .upto = .{ .most = size[0] } }, .content = .{ 0, size[1] +| ui.px(3) } });
    const pressed = try linked(ui, theme, text, style);
    try ui.close();
    return pressed;
}

/// The last part made as a link of `text`.
fn linked(ui: *Ui, theme: *const themes.Theme, text: []const u8, style: uis.Style) !bool {
    const state = try ui.interact(.{ .focusable = true });
    if (state.focused) try ui.paint(.{ .border = .{ .color = theme.palette.focus, .width = ring(ui, 2), .radius = 2 } });
    const color = if (state.hovered) theme.palette.text else theme.palette.accent;
    try ui.paint(.{ .text = .{ .text = text, .style = style, .color = color, .middle = false } });
    try ui.paint(.{ .segment = .{ .from = .{ 0, 0.94 }, .to = .{ 1, 0.94 }, .width = ring(ui, 1), .color = color } });
    return activated(ui, state);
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
    return checkboxOf(ui, theme, key, checked, .{ .text = text });
}

/// A box to check and its text; `width`: of the two, the text cut to it.
pub const Check = struct { text: []const u8, width: uis.Size = .fit };

pub fn checkboxOf(ui: *Ui, theme: *const themes.Theme, key: uis.Key, checked: *bool, shown: Check) !bool {
    const text = shown.text;
    const style = themes.style(themes.regular, theme.sizes.body, ui.scale);
    const side = ui.px(18);
    const height: uis.Size = .{ .fixed = ui.px(theme.row) };
    _ = try ui.open(key, .{ .axis = .row, .width = shown.width, .gap = ui.px(theme.space.medium), .cross = .center, .height = height });
    const state = try ui.interact(.{ .focusable = true });
    const flipped = activated(ui, state);
    if (flipped) checked.* = !checked.*;
    _ = try ui.open(.{ .name = "box" }, .{ .width = .{ .fixed = side }, .height = .{ .fixed = side }, .padding = .all(ui.px(3)) });
    const fill = if (checked.*) theme.palette.primary else shade(theme, state, theme.palette.surface);
    try ui.paint(.{ .fill = .{ .color = fill, .radius = 4 } });
    try outline(ui, theme, state.focused, 4);
    if (checked.*) {
        _ = try ui.leaf(.{ .name = "mark" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 } });
        try ui.paint(.{ .icon = .{ .icon = .check, .color = theme.palette.on_primary } });
    }
    try ui.close();
    const size = try ui.measure(text, style);
    const free = shown.width == .fit;
    const width: uis.Size = if (free) .fit else .{ .upto = .{ .most = size[0] } };
    _ = try ui.leaf(.{ .name = "label" }, .{ .width = width, .content = .{ if (free) size[0] else 0, size[1] } });
    try ui.paint(.{ .text = .{ .text = text, .style = style, .color = theme.palette.text } });
    try ui.close();
    return flipped;
}
