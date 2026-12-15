//! The look in one place: colors, spaces, corners and type sizes. Widgets take their colors and sizes from a `Theme`;
//! spaces and sizes are logical pixels and points (the UI scales them).
const commands = @import("gfx/commands.zig");
const texts = @import("gfx/text/layout.zig");
const Color = commands.Color;

// fields: 17
pub const Palette = struct {
    /// Behind everything.
    background: Color,
    /// Fields, cards, lists.
    surface: Color,
    /// Over the screen: dialogs.
    raised: Color,
    text: Color,
    /// Labels, hints, placeholders.
    muted: Color,
    primary: Color,
    on_primary: Color,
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
    /// Dims the screen behind a dialog.
    scrim: Color,
    /// A row every other.
    stripe: Color,
};

pub const Space = struct { small: i32 = 4, medium: i32 = 8, large: i32 = 16, huge: i32 = 24 };

/// Points (1/72 in at scale 1, as the font's units in pixels).
pub const Sizes = struct { caption: u16 = 12, body: u16 = 14, title: u16 = 18, heading: u16 = 24 };

/// `FontId` of each face in the fonts the platform draws with.
pub const regular: commands.FontId = @enumFromInt(0);
pub const bold: commands.FontId = @enumFromInt(1);

pub const Theme = struct {
    palette: Palette,
    space: Space = .{},
    sizes: Sizes = .{},
    /// Corners of buttons, fields and cards.
    radius: u16 = 6,
    /// Height of a row of lists and tables, and of buttons and fields.
    row: i32 = 32,
};

/// The text style of `points` in `font`, at the UI's `scale` (1/120).
pub fn style(font: commands.FontId, points: u16, scale: u16) texts.Style {
    return .{ .font = font, .size = points *| 64, .scale = scale };
}

fn rgb(value: u24) Color {
    return .{ .r = @truncate(value >> 16), .g = @truncate(value >> 8), .b = @truncate(value), .a = 255 };
}

pub const light: Theme = .{ .palette = .{
    .background = rgb(0xF6F7F9),
    .surface = rgb(0xFFFFFF),
    .raised = rgb(0xFFFFFF),
    .text = rgb(0x1F2328),
    .muted = rgb(0x656D76),
    .primary = rgb(0x1F6FEB),
    .on_primary = rgb(0xFFFFFF),
    .border = rgb(0xD0D7DE),
    .focus = rgb(0x0969DA),
    .hover = rgb(0xEEF1F4),
    .pressed = rgb(0xDDE3EA),
    .selection = rgb(0xB6D7FF),
    .positive = rgb(0x1A7F37),
    .negative = rgb(0xCF222E),
    .warning = rgb(0x9A6700),
    .scrim = .{ .r = 0, .g = 0, .b = 0, .a = 96 },
    .stripe = rgb(0xF6F8FA),
} };
