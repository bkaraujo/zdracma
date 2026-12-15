//! An item of the side menu: 36 high, the chosen one in the accent's tint.
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const buttons = @import("ui/widgets/button.zig");
const texts = @import("ui/widgets/text.zig");
const Ui = uis.Ui;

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
