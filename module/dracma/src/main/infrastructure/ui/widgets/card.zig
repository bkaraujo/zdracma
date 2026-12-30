//! Cards: a bordered panel (`begin`/`end`), and the card of one figure, its label above it (`stat`); the figure that
//! sums up the others stands out in the accent's tint.
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

/// `highlight`: in the accent's tint, with its border.
pub const Options = struct { width: uis.Size = .{ .grow = 1 }, height: uis.Size = .fit, axis: uis.Axis = .column, highlight: bool = false };

/// Opens the card; its children go inside the padding.
pub fn begin(ui: *Ui, theme: *const themes.Theme, key: uis.Key, options: Options) !void {
    _ = try open(ui, theme, key, options);
}

fn open(ui: *Ui, theme: *const themes.Theme, key: uis.Key, options: Options) !uis.Id {
    const padding: uis.Insets = .symmetric(ui.px(theme.space.large), ui.px(14));
    const gap = ui.px(theme.space.medium);
    const box: uis.Box = .{ .axis = options.axis, .width = options.width, .height = options.height, .padding = padding, .gap = gap };
    const id = try ui.open(key, box);
    const radius = theme.radius +| 2;
    const p = theme.palette;
    try ui.paint(.{ .fill = .{ .color = if (options.highlight) p.accent_tint else p.surface, .radius = radius } });
    try ui.paint(.{ .border = .{ .color = if (options.highlight) p.accent else p.border, .radius = radius } });
    return id;
}

pub fn end(ui: *Ui) !void {
    try ui.close();
}

/// The figure of a card: without a `color` it has the text's, an empty `note` takes no line, and `highlight` marks the
/// one that sums up the others.
pub const Stat = struct { label: []const u8, value: []const u8, color: ?uis.Color = null, note: []const u8 = "", highlight: bool = false };

/// A figure in the largest type that fits the card, with its label and a note under it.
pub fn stat(ui: *Ui, theme: *const themes.Theme, key: uis.Key, figure: Stat) !void {
    const id = try open(ui, theme, key, .{ .highlight = figure.highlight });

    const texts = @import("infrastructure/ui/widgets/text.zig");
    const style = texts.styleOf(ui, theme, .heading);
    const height = (try ui.measure(figure.value, style))[1];
    try texts.label(ui, theme, .{ .name = "label" }, figure.label, .{ .kind = .caption, .width = .{ .grow = 1 } });
    // As high as the largest type, whichever is used: the cards side by side keep their lines together.
    _ = try ui.open(.{ .name = "figure" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .fixed = height }, .cross = .center });
    const kind = try kindOf(ui, theme, id, figure.value);
    const color = figure.color orelse theme.palette.text;
    try texts.label(ui, theme, .{ .name = "value" }, figure.value, .{ .kind = kind, .width = .{ .grow = 1 }, .color = color });
    try ui.close();
    if (figure.note.len > 0) try texts.label(ui, theme, .{ .name = "note" }, figure.note, .{ .kind = .caption, .width = .{ .grow = 1 } });
    try end(ui);
}

/// The largest type in which `value` fits the card `id`, as wide as it was drawn last; the first time, it is not known.
fn kindOf(ui: *Ui, theme: *const themes.Theme, id: uis.Id, value: []const u8) !@import("infrastructure/ui/widgets/text.zig").Kind {
    const texts = @import("infrastructure/ui/widgets/text.zig");
    const rect = ui.rectOf(id) orelse {
        ui.unmeasured = true;
        return .heading;
    };
    const wide = rect.w - 2 * ui.px(theme.space.large);
    for ([_]texts.Kind{ .heading, .title, .strong }) |kind| {
        if ((try ui.measure(value, texts.styleOf(ui, theme, kind)))[0] <= wide) return kind;
    }
    return .tag;
}
