//! Small marks: a badge in a tone (a state: Inativa), the same with an icon (`marked`), one state chosen among several
//! (`choice`), a chip that turns on and off (a filter), and a colored dot (a category).
const icons = @import("infrastructure/ui/gfx.zig").icons;
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const Color = uis.Color;
const Ui = uis.Ui;
const texts = @import("infrastructure/ui/widgets/text.zig");

/// What a mark means, told by its colors (`colors`).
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

/// How a state shows: its icon, its word and its tone.
pub const Mark = struct { icon: icons.Icon, text: []const u8, tone: Tone };

/// The side of the icon of a `Mark`.
const icon_side = 12;

/// A badge with the icon of the state before its word.
pub fn marked(ui: *Ui, theme: *const themes.Theme, key: uis.Key, mark: Mark) !void {
    const padding: uis.Insets = .symmetric(ui.px(theme.space.medium), ui.px(2));
    _ = try ui.open(key, .{ .axis = .row, .padding = padding, .gap = ui.px(theme.space.small), .cross = .center });
    const pair = colors(theme, mark.tone);
    try ui.paint(.{ .fill = .{ .color = pair[1], .radius = 10 } });
    try face(ui, theme, mark, pair[0], false);
    try ui.close();
}

/// The icon and the word, in `color`; `yields`: the word is cut where there is no room for it.
fn face(ui: *Ui, theme: *const themes.Theme, mark: Mark, color: Color, yields: bool) !void {
    const side: uis.Size = .{ .fixed = ui.px(icon_side) };
    _ = try ui.leaf(.{ .name = "icon" }, .{ .width = side, .height = side });
    try ui.paint(.{ .icon = .{ .icon = mark.icon, .color = color } });
    try texts.label(ui, theme, .{ .name = "text" }, mark.text, .{ .kind = .tag, .color = color, .yields = yields });
}

/// One of several states, side by side in a box as high as a field, all as wide as the widest: the chosen one in its
/// tone. Inside a row; where it is narrow, the words are cut. True when `chosen` changed.
pub fn choice(ui: *Ui, theme: *const themes.Theme, key: uis.Key, marks: []const Mark, chosen: *usize) !bool {
    const inset = ui.px(3);
    const padding = ui.px(theme.space.medium);
    var widest: i32 = 0;
    for (marks) |mark| widest = @max(widest, (try ui.measure(mark.text, texts.styleOf(ui, theme, .tag)))[0]);
    const each = widest + ui.px(icon_side) + ui.px(theme.space.small) + 2 * padding;
    const most = each * @as(i32, @intCast(marks.len)) + 2 * inset;
    const height: uis.Size = .{ .fixed = ui.px(theme.row) };
    _ = try ui.open(key, .{ .axis = .row, .width = .{ .upto = .{ .most = most } }, .height = height, .padding = .all(inset) });
    try ui.paint(.{ .border = .{ .color = theme.palette.border, .radius = theme.radius } });
    const before = chosen.*;
    for (marks, 0..) |mark, index| {
        const fills: uis.Size = .{ .grow = 1 };
        const gap = ui.px(theme.space.small);
        const box: uis.Box = .{ .axis = .row, .width = fills, .height = fills, .padding = .symmetric(padding, 0), .gap = gap, .cross = .center };
        _ = try ui.open(.{ .index = index }, box);
        const state = try ui.interact(.{ .focusable = true });

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        const pair = colors(theme, mark.tone);
        const on = index == before;
        const fill = if (on) pair[1] else buttons.shade(theme, state, theme.palette.surface);
        try ui.paint(.{ .fill = .{ .color = fill, .radius = 4 } });
        if (state.focused) try ui.paint(.{ .border = .{ .color = theme.palette.focus, .width = buttons.ring(ui, 2), .radius = 4 } });
        try face(ui, theme, mark, if (on) pair[0] else theme.palette.muted, true);
        try ui.close();
        if (buttons.activated(ui, state)) chosen.* = index;
    }
    try ui.close();
    const changed = chosen.* != before;
    if (changed) ui.input.edited();
    return changed;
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
