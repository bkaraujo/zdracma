//! The look in one place: colors (light and dark), spaces, corners, type sizes and the screen's frame. Widgets take
//! their colors and sizes from a `Theme`; spaces and sizes are logical pixels and points (the UI scales them).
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

pub const Space = struct { small: i32 = 4, medium: i32 = 8, large: i32 = 16, huge: i32 = 24 };

/// Points (1/72 in at scale 1, as the font's units in pixels).
pub const Sizes = struct { caption: u16 = 12, body: u16 = 14, title: u16 = 18, heading: u16 = 24, display: u16 = 36 };

/// `FontId` of each face in the fonts the platform draws with.
pub const regular: commands.FontId = @fromBackingInt(@intCast(0));
pub const bold: commands.FontId = @fromBackingInt(@intCast(1));

pub const Theme = struct {
    palette: Palette,
    space: Space = .{},
    sizes: Sizes = .{},
    /// Corners of buttons, fields and cards.
    radius: u16 = 6,
    /// Height of a row of lists and tables, and of buttons and fields.
    row: i32 = 32,
    layout: Layout = .{},
};

/// The text style of `points` in `font`, at the UI's `scale` (1/120).
pub fn style(font: commands.FontId, points: u16, scale: u16) texts.Style {
    return .{ .font = font, .size = points *| 64, .scale = scale };
}

/// The scale (1/120) that makes the body text `points` high where it would be `Sizes.body` at `scale`: what is
/// described with it, its texts, rows and widths, grows alike.
pub fn scaled(scale: u16, points: u8) u16 {
    const body: u32 = (Sizes{}).body;
    return @intCast((@as(u32, scale) * points + body / 2) / body);
}

fn rgb(value: u24) Color {
    return .{ .r = @truncate(value >> 16), .g = @truncate(value >> 8), .b = @truncate(value), .a = 255 };
}

/// The screen's frame (E3.7): side bar, top bar and the panel that opens on the right.
pub const Layout = struct { sidebar: i32 = 220, sidebar_collapsed: i32 = 64, topbar: i32 = 48, panel: i32 = 380 };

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
pub const light: Theme = .{ .palette = .{
    .background = rgb(0xF8FAFC),
    .side = rgb(0xF1F5F9),
    .surface = rgb(0xFFFFFF),
    .raised = rgb(0xFFFFFF),
    .text = rgb(0x0F172A),
    .muted = rgb(0x64748B),
    .primary = rgb(0x2563EB),
    .on_primary = rgb(0xFFFFFF),
    .accent = rgb(0x2563EB),
    .border = rgb(0xE2E8F0),
    .focus = rgb(0x3B82F6),
    .hover = rgb(0xE9EEF5),
    .pressed = rgb(0xE2E8F0),
    .selection = rgb(0xDBEAFE),
    .positive = rgb(0x047857),
    .negative = rgb(0xDC2626),
    .warning = rgb(0xB45309),
    .positive_tint = rgb(0xECFDF5),
    .negative_tint = rgb(0xFEF2F2),
    .warning_tint = rgb(0xFFFBEB),
    .accent_tint = rgb(0xEFF6FF),
    .scrim = .{ .r = 15, .g = 23, .b = 42, .a = 96 },
    .stripe = rgb(0xF8FAFC),
} };

/// Dark slate, after the prototype's guide. The primary button keeps the light scheme's blue, for contrast.
pub const dark: Theme = .{ .palette = .{
    .background = rgb(0x111216),
    .side = rgb(0x14161B),
    .surface = rgb(0x181A20),
    .raised = rgb(0x1E2128),
    .text = rgb(0xF3F4F6),
    .muted = rgb(0x9CA3AF),
    .primary = rgb(0x2563EB),
    .on_primary = rgb(0xFFFFFF),
    .accent = rgb(0x60A5FA),
    .border = rgb(0x22262F),
    .focus = rgb(0x60A5FA),
    .hover = rgb(0x20232B),
    .pressed = rgb(0x2C313C),
    .selection = rgb(0x1B2740),
    .positive = rgb(0x10B981),
    .negative = rgb(0xF87171),
    .warning = rgb(0xF59E0B),
    .positive_tint = rgb(0x0F2A22),
    .negative_tint = rgb(0x2E1719),
    .warning_tint = rgb(0x2D2210),
    .accent_tint = rgb(0x1B2740),
    .scrim = .{ .r = 0, .g = 0, .b = 0, .a = 160 },
    .stripe = rgb(0x15171C),
} };
