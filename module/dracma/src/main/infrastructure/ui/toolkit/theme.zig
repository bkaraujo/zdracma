//! The look in one place: colors (light and dark), spaces, corners, type sizes and the screen's frame. The values are
//! those of `src/web/theme.css`, which the web client also uses, read while compiling: a field is the property of its
//! name (`on_primary` is `--on-primary`), and one missing there doesn't compile. Widgets take their colors and sizes
//! from a `Theme`; spaces and sizes are logical pixels and points (the UI scales them).
const css = @import("commons/lang/css.zig");
const commands = @import("infrastructure/ui/gfx/commands.zig");
const Color = commands.Color;
const texts = @import("infrastructure/ui/gfx/text/layout.zig");

// fields: 23
pub const Palette = struct {
    /// Behind everything.
    background: Color,
    /// The side bar.
    side: Color,
    /// Fields, cards, lists.
    surface: Color,
    /// Over the screen: dialogs.
    raised: Color,
    text: Color,
    /// Labels, hints, placeholders.
    muted: Color,
    /// The primary button.
    primary: Color,
    on_primary: Color,
    /// Links, quiet buttons, the chosen item of the menu.
    accent: Color,
    border: Color,
    /// The ring of the part that has the keyboard.
    focus: Color,
    hover: Color,
    pressed: Color,
    selection: Color,
    /// Money in and out, warnings.
    positive: Color,
    negative: Color,
    /// Close to a limit (a budget near its end).
    warning: Color,
    /// Backgrounds of badges and cells in the tones above.
    positive_tint: Color,
    negative_tint: Color,
    warning_tint: Color,
    accent_tint: Color,
    /// Dims the screen behind a dialog.
    scrim: Color,
    /// A row every other.
    stripe: Color,
};

/// The gaps and paddings, in logical pixels: the `--space-` properties of the sheet.
pub const Space = struct { small: i32, medium: i32, large: i32, huge: i32 };

/// Points (1/72 in at scale 1, as the font's units in pixels).
pub const Sizes = struct { caption: u16, body: u16, title: u16, heading: u16, display: u16 };

/// `FontId` of each face in the fonts the platform draws with.
pub const regular: commands.FontId = @fromBackingInt(@intCast(0));
pub const bold: commands.FontId = @fromBackingInt(@intCast(1));

/// All a widget takes its look from. Only the palette changes with the scheme: the rest is read from the sheet.
pub const Theme = struct {
    palette: Palette,
    space: Space = css.properties(Space, sheet, root, "space-"),
    sizes: Sizes = css.properties(Sizes, sheet, root, "size-"),
    /// Corners of buttons, fields and cards.
    radius: u16 = frame.radius,
    /// Height of a row of lists and tables, and of buttons and fields.
    row: i32 = frame.row,
    layout: Layout = css.properties(Layout, sheet, root, "layout-"),
};

/// The CSS the values are read from, while compiling.
const sheet = @embedFile("theme.css");
/// The rule of the sheet with the light colors and what both schemes share.
const root = ":root";
/// The measures of `Theme` whose properties have no prefix in the sheet.
const frame = css.properties(struct { radius: u16, row: i32 }, sheet, root, "");

/// The text style of `points` in `font`, at the UI's `scale` (1/120).
pub fn style(font: commands.FontId, points: u16, scale: u16) texts.Style {
    return .{ .font = font, .size = points *| 64, .scale = scale };
}

/// The scale (1/120) that makes the body text `points` high where it would be `Sizes.body` at `scale`: what is
/// described with it, its texts, rows and widths, grows alike.
pub fn scaled(scale: u16, points: u8) u16 {
    const body: u32 = light.sizes.body;
    return @intCast((@as(u32, scale) * points + body / 2) / body);
}

fn rgb(value: u24) Color {
    return .{ .r = @truncate(value >> 16), .g = @truncate(value >> 8), .b = @truncate(value), .a = 255 };
}

/// The screen's frame (E3.7): side bar, top bar and the panel that opens on the right.
pub const Layout = struct { sidebar: i32, sidebar_collapsed: i32, topbar: i32, panel: i32 };

/// Which of the two palettes shows; what the user chose, which may follow the system, is `Choice` of the shell.
pub const Scheme = enum { light, dark };

/// Series of charts and categories, the same in both schemes: blue, amber, cyan, green, purple, orange, pink, teal,
/// lime and slate.
pub const series = [_]Color{
    rgb(0x3B82F6), rgb(0xF59E0B), rgb(0x06B6D4), rgb(0x10B981), rgb(0xA855F7),
    rgb(0xF97316), rgb(0xEC4899), rgb(0x14B8A6), rgb(0x22C55E), rgb(0x94A3B8),
};

pub fn of(scheme: Scheme) *const Theme {
    return switch (scheme) {
        .light => &light,
        .dark => &dark,
    };
}

/// Slate on white, after the prototype's guide.
pub const light: Theme = .{ .palette = css.properties(Palette, sheet, root, "") };

/// Dark slate, after the prototype's guide.
pub const dark: Theme = .{ .palette = css.properties(Palette, sheet, root ++ "[data-scheme=\"dark\"]", "") };
