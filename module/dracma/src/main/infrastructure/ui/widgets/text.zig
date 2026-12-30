//! Labels: one line of text in the theme's sizes, cut with an ellipsis when its part is narrower.
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

/// `strong`: the body in bold; `tag`: the caption in bold; `display`: the one figure of a screen.
pub const Kind = enum { body, muted, caption, title, heading, strong, tag, display };

/// How a label looks; without a `color` it has the one of its kind.
pub const Options = struct {
    kind: Kind = .body,
    /// `.fit`: as wide as the text; otherwise the text is cut to the part.
    width: uis.Size = .fit,
    alignment: uis.TextAlign = .left,
    color: ?uis.Color = null,
    /// As wide as the text while its parent, a row, has the room; cut when it does not.
    yields: bool = false,
};

pub fn label(ui: *Ui, theme: *const themes.Theme, key: uis.Key, text: []const u8, options: Options) !void {
    const style = styleOf(ui, theme, options.kind);
    const size = try ui.measure(text, style);
    const content: [2]i32 = .{ if (options.width == .fit) size[0] else 0, size[1] };
    if (options.yields) {
        _ = try ui.leaf(key, .{ .width = .{ .upto = .{ .most = size[0] } }, .content = .{ 0, size[1] } });
    } else _ = try ui.leaf(key, .{ .width = options.width, .content = content });
    const quiet = options.kind == .muted or options.kind == .caption or options.kind == .tag;
    const color = options.color orelse if (quiet) theme.palette.muted else theme.palette.text;
    try ui.paint(.{ .text = .{ .text = text, .style = style, .color = color, .alignment = options.alignment } });
}

pub fn styleOf(ui: *const Ui, theme: *const themes.Theme, kind: Kind) uis.Style {
    return switch (kind) {
        .body, .muted => themes.style(themes.regular, theme.sizes.body, ui.scale),
        .caption => themes.style(themes.regular, theme.sizes.caption, ui.scale),
        .title => themes.style(themes.bold, theme.sizes.title, ui.scale),
        .strong => themes.style(themes.bold, theme.sizes.body, ui.scale),
        .tag => themes.style(themes.bold, theme.sizes.caption, ui.scale),
        .heading => themes.style(themes.bold, theme.sizes.heading, ui.scale),
        .display => themes.style(themes.bold, theme.sizes.display, ui.scale),
    };
}
