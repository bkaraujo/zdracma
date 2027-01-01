//! The types of `gfx/commands`. The functions are in the other files of the directory; a type names the ones that are
//! its methods.
const std = @import("std");

const commands_of = @import("infrastructure/ui/gfx/commands/commands.zig");
const list = @import("infrastructure/ui/gfx/commands/list.zig");

/// 26.6 fixed point: 64 = 1 px.
pub const Fixed = i32;

/// A place between pixels, in 26.6: an end of a `Line`.
pub const Point = struct { x: Fixed, y: Fixed };

/// Whole pixels; empty when `w` or `h` is not positive.
pub const Rect = struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,

    pub const empty: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };

    pub const isEmpty = commands_of.isEmpty;
    pub const right = commands_of.right;
    pub const bottom = commands_of.bottom;
    pub const span = commands_of.span;
    pub const intersect = commands_of.intersect;
    pub const unite = commands_of.unite;
    pub const contains = commands_of.contains;
    pub const area = commands_of.area;
    pub const outset = commands_of.outset;
};

/// 8-bit RGBA, not premultiplied.
pub const Color = struct { r: u8, g: u8, b: u8, a: u8 };

/// Index in the client's table of fonts.
pub const FontId = enum(u8) { _ };

/// Names an image to the `ImageSource` of the backend, which has its pixels.
pub const ImageId = enum(u32) { _ };

/// What tells one glyph bitmap from another: two glyphs of the same key have the same pixels.
pub const GlyphKey = struct {
    font: FontId,
    /// Index of the glyph in the font, not the code point.
    glyph: u16,
    /// Logical size in 1/64 px.
    size: u16,
    /// 1/120.
    scale: u16,
    /// Horizontal position in quarters of a pixel.
    subpixel: u2,
};

/// A filled rectangle; `radius`, in pixels, rounds its corners.
pub const Fill = struct { rect: Rect, radius: u16 = 0, color: Color };

/// Drawn inside `rect`.
pub const Border = struct { rect: Rect, radius: u16 = 0, width: u16, color: Color };

/// Butt ends; `width` in 26.6.
pub const Line = struct { from: Point, to: Point, width: Fixed, color: Color };

/// `origin` is the pen position of the glyph; `bounds`, the pixels it may touch, comes from whoever makes the command.
pub const Glyph = struct { key: GlyphKey, origin: [2]i32, bounds: Rect, color: Color };

/// Scaled to fill `dest`; `generation` changes when the pixels do.
pub const Image = struct { id: ImageId, generation: u32 = 0, dest: Rect };

/// One thing to draw, in the order of the list; between a `push_clip` and its `pop_clip`, cut to the rectangle.
pub const Command = union(enum) {
    fill: Fill,
    border: Border,
    line: Line,
    glyph: Glyph,
    image: Image,
    push_clip: Rect,
    pop_clip,
};

/// Why a list refuses a command, or to finish: `Overflow` is a rectangle whose far edges do not fit an `i32`.
pub const Error = error{ UnbalancedClip, ClipTooDeep, Overflow };

/// The commands of a frame, in the frame's arena (`scratch`): it has no `deinit`. A command that draws nothing is not
/// added, so the UI cannot count on the index of a command.
pub const List = struct {
    commands: std.ArrayList(Command) = .empty,
    /// Clips open.
    depth: u8 = 0,

    pub const empty: List = .{};

    pub const fill = list.fill;
    pub const border = list.border;
    pub const line = list.line;
    pub const glyph = list.glyph;
    pub const image = list.image;
    pub const pushClip = list.pushClip;
    pub const popClip = list.popClip;
    pub const finish = list.finish;
};
