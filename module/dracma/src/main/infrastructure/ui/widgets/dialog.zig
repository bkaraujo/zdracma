//! A dialog over the screen: describe it last, at the root, between `begin` and `end`. The screen behind is dimmed and
//! takes no clicks; Tab stays inside. Escape, or a click on the dimmed screen, asks to close it (the app decides).
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const texts = @import("infrastructure/ui/widgets/text.zig");

/// True when the user asked to close it.
pub fn begin(ui: *Ui, theme: *const themes.Theme, key: uis.Key, title: []const u8, width: i32) !bool {
    _ = try ui.open(key, .{ .layer = true, .justify = .center, .cross = .center });
    try ui.paint(.{ .fill = .{ .color = theme.palette.scrim } });
    const outside = try ui.interact(.{});
    ui.trapFocus();
    const padding = ui.px(theme.space.huge);
    _ = try ui.open(.{ .name = "card" }, .{ .width = .{ .fixed = ui.px(width) }, .padding = .all(padding), .gap = ui.px(theme.space.large) });
    try ui.paint(.{ .fill = .{ .color = theme.palette.raised, .radius = theme.radius *| 2 } });
    try ui.paint(.{ .border = .{ .color = theme.palette.border, .radius = theme.radius *| 2 } });
    _ = try ui.interact(.{});
    try texts.label(ui, theme, .{ .name = "title" }, title, .{ .kind = .title, .width = .{ .grow = 1 } });
    return outside.clicked or ui.input.take(.escape, .{});
}

/// A row of buttons at the dialog's foot, to the right.
pub fn actions(ui: *Ui, theme: *const themes.Theme) !void {
    _ = try ui.open(.{ .name = "actions" }, .{ .axis = .row, .width = .{ .grow = 1 }, .justify = .end, .gap = ui.px(theme.space.medium) });
}

pub fn end(ui: *Ui) !void {
    try above(ui);
    try ui.close();
}

/// Closes the card but not the dialog: what is described until `close` floats over the card (a dropdown's list).
pub fn above(ui: *Ui) !void {
    try ui.close();
}

/// Closes the dialog after `above`.
pub fn close(ui: *Ui) !void {
    try ui.close();
}

/// The line of what was refused: always there, empty until something is, so the dialog keeps its size when it shows.
pub fn said(ui: *Ui, theme: *const themes.Theme, text: []const u8) !void {
    const height = (try ui.measure("Ág", texts.styleOf(ui, theme, .body)))[1];
    _ = try ui.open(.{ .name = "said" }, .{ .width = .{ .grow = 1 }, .height = .{ .fixed = height } });
    try texts.label(ui, theme, .{ .name = "text" }, text, .{ .width = .{ .grow = 1 }, .color = theme.palette.negative });
    try ui.close();
}
