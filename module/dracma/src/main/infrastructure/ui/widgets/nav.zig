//! The side menu: its items (36 high, the chosen one in the accent's tint), the heads of its groups and the choices
//! shown by an icon.
const std = @import("std");

const icons = @import("infrastructure/ui/gfx/icons.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const scrollers = @import("infrastructure/ui/widgets/scroller.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// True when it was chosen.
pub fn item(ui: *Ui, theme: *const themes.Theme, key: uis.Key, text: []const u8, chosen: bool) !bool {
    const style = texts.styleOf(ui, theme, if (chosen) .strong else .body);
    const padding: uis.Insets = .symmetric(ui.px(theme.space.medium + theme.space.small), 0);
    const box: uis.Box = .{ .width = .{ .grow = 1 }, .height = .{ .fixed = ui.px(36) }, .padding = padding, .justify = .center };
    _ = try ui.open(key, box);
    const state = try ui.interact(.{ .focusable = true });
    const p = theme.palette;
    const clear: uis.Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
    const fill = if (chosen) p.accent_tint else buttons.shade(theme, state, clear);
    if (fill.a > 0) try ui.paint(.{ .fill = .{ .color = fill, .radius = theme.radius } });
    if (state.focused) try ui.paint(.{ .border = .{ .color = p.focus, .width = buttons.ring(ui, 2), .radius = theme.radius } });
    _ = try ui.leaf(.{ .name = "text" }, .{ .width = .{ .grow = 1 }, .content = try ui.measure(text, style) });
    try ui.paint(.{ .text = .{ .text = text, .style = style, .color = if (chosen) p.accent else p.text } });
    try ui.close();
    return buttons.activated(ui, state);
}

/// A group of the menu that opens and closes (a sanfona): its name and how many screens it has.
pub const Group = struct { text: []const u8, count: usize, open: bool };

/// The head of a group, 32 high: a chevron (down when open), its name in bold and its count. True when pressed.
pub fn group(ui: *Ui, theme: *const themes.Theme, key: uis.Key, value: Group) !bool {
    const padding: uis.Insets = .symmetric(ui.px(theme.space.small + 2), 0);
    const height: uis.Size = .{ .fixed = ui.px(32) };
    const box: uis.Box = .{ .axis = .row, .width = .{ .grow = 1 }, .height = height, .padding = padding, .cross = .center, .gap = ui.px(8) };
    _ = try ui.open(key, box);
    const state = try ui.interact(.{ .focusable = true });
    const clear: uis.Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
    const fill = buttons.shade(theme, state, clear);
    if (fill.a > 0) try ui.paint(.{ .fill = .{ .color = fill, .radius = theme.radius } });
    if (state.focused) try ui.paint(.{ .border = .{ .color = theme.palette.focus, .width = buttons.ring(ui, 2), .radius = theme.radius } });
    const side: uis.Size = .{ .fixed = ui.px(12) };
    _ = try ui.leaf(.{ .name = "chevron" }, .{ .width = side, .height = side });
    const width = buttons.ring(ui, 2);
    for (if (value.open) &down else &right) |stroke| {
        try ui.paint(.{ .segment = .{ .from = stroke[0], .to = stroke[1], .width = width, .color = theme.palette.muted } });
    }
    try texts.label(ui, theme, .{ .name = "text" }, value.text, .{ .kind = .strong, .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "count" }, try std.fmt.allocPrint(ui.scratch, "{d}", .{value.count}), .{ .kind = .caption });
    try ui.close();
    return buttons.activated(ui, state);
}

/// The chevron of an open group: two strokes, each from a point to another in fractions of its square.
const down = [_][2][2]f32{ .{ .{ 0.2, 0.35 }, .{ 0.5, 0.65 } }, .{ .{ 0.5, 0.65 }, .{ 0.8, 0.35 } } };
/// The chevron of a closed group, as `down`.
const right = [_][2][2]f32{ .{ .{ 0.35, 0.2 }, .{ 0.65, 0.5 } }, .{ .{ 0.65, 0.5 }, .{ 0.35, 0.8 } } };

/// One of a row shown by an icon (light, dark, the system's, Configuração, Sair): 32 by 28, the chosen one in the
/// accent's tint, its icon 16 square. True when pressed.
pub fn choice(ui: *Ui, theme: *const themes.Theme, key: uis.Key, icon: icons.Icon, chosen: bool) !bool {
    const box: uis.Box = .{ .width = .{ .fixed = ui.px(32) }, .height = .{ .fixed = ui.px(28) }, .justify = .center, .cross = .center };
    _ = try ui.open(key, box);
    const state = try ui.interact(.{ .focusable = true });
    const p = theme.palette;
    const clear: uis.Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };
    const fill = if (chosen) p.accent_tint else buttons.shade(theme, state, clear);
    if (fill.a > 0) try ui.paint(.{ .fill = .{ .color = fill, .radius = theme.radius } });
    if (state.focused) try ui.paint(.{ .border = .{ .color = p.focus, .width = buttons.ring(ui, 2), .radius = theme.radius } });
    const side: uis.Size = .{ .fixed = ui.px(16) };
    _ = try ui.leaf(.{ .name = "icon" }, .{ .width = side, .height = side });
    try ui.paint(.{ .icon = .{ .icon = icon, .color = if (chosen) p.accent else p.muted } });
    try ui.close();
    return buttons.activated(ui, state);
}

/// Opens the part of the menu where the screens go, `gap` apart: it takes the room there is, and scrolls when it is not
/// enough.
pub fn begin(ui: *Ui, gap: i32) !void {
    try scrollers.shrinking(ui, gap, .{ .grow = 1 });
}

pub fn end(ui: *Ui) !void {
    try scrollers.endShrinking(ui);
}
