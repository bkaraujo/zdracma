//! Cards: a bordered panel (`begin`/`end`), and the card of one figure, its label above it (`stat`); the figure that
//! sums up the others stands out in the accent's tint.
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

/// `highlight`: in the accent's tint, with its border.
pub const Options = struct { width: uis.Size = .{ .grow = 1 }, height: uis.Size = .fit, axis: uis.Axis = .column, highlight: bool = false };

/// Opens the card; its children go inside the padding.
pub fn begin(ui: *Ui, theme: *const themes.Theme, key: uis.Key, options: Options) !void {
    const padding: uis.Insets = .symmetric(ui.px(theme.space.large), ui.px(14));
    const gap = ui.px(theme.space.medium);
    const box: uis.Box = .{ .axis = options.axis, .width = options.width, .height = options.height, .padding = padding, .gap = gap };
    _ = try ui.open(key, box);
    const radius = theme.radius +| 2;
    const p = theme.palette;
    try ui.paint(.{ .fill = .{ .color = if (options.highlight) p.accent_tint else p.surface, .radius = radius } });
    try ui.paint(.{ .border = .{ .color = if (options.highlight) p.accent else p.border, .radius = radius } });
}

pub fn end(ui: *Ui) !void {
    try ui.close();
}

pub const Stat = struct { label: []const u8, value: []const u8, color: ?uis.Color = null, note: []const u8 = "", highlight: bool = false };

/// A figure in large type, with its label and a note under it.
pub fn stat(ui: *Ui, theme: *const themes.Theme, key: uis.Key, figure: Stat) !void {
    try begin(ui, theme, key, .{ .highlight = figure.highlight });

    const texts = @import("infrastructure/ui/widgets/text.zig");
    try texts.label(ui, theme, .{ .name = "label" }, figure.label, .{ .kind = .caption, .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "value" }, figure.value, .{ .kind = .heading, .width = .{ .grow = 1 }, .color = figure.color });
    if (figure.note.len > 0) try texts.label(ui, theme, .{ .name = "note" }, figure.note, .{ .kind = .caption, .width = .{ .grow = 1 } });
    try end(ui);
}
