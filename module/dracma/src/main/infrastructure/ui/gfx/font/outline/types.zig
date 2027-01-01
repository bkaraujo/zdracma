//! The types of `gfx/font/outline`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const outlines = @import("infrastructure/ui/gfx/font/outline/outline.zig");
const pens = @import("infrastructure/ui/gfx/font/outline/pen.zig");
const rasterizer = @import("infrastructure/ui/gfx/font/outline/rasterizer.zig");
const raster = @import("infrastructure/ui/gfx/raster.zig");

/// A point of a contour; off the curve, it is the control point of a quadratic.
pub const Point = struct { x: f32, y: f32, on: bool };

/// Contours of points in font units, y up; `contour_ends` holds the index of the last point of each.
pub const Outline = struct {
    points: std.ArrayList(Point) = .empty,
    contour_ends: std.ArrayList(u32) = .empty,
    /// Work of the `glyf` reader, kept to reuse its memory.
    flags: std.ArrayList(u8) = .empty,

    pub const deinit = outlines.deinit;
    pub const clear = outlines.clear;
};

/// Coverage of a glyph, 0 to 255, row after row; `left` and `top` place its top left pixel from the pen, y down.
pub const Bitmap = struct { pixels: []const u8, width: u16, height: u16, left: i16, top: i16 };

/// `pixel_size`: the em in pixels, 26.6; `subpixel`: quarters of a pixel the pen is to the right.
pub const Spec = struct { units_per_em: u16, pixel_size: commands.Fixed, subpixel: u2 = 0 };

/// The em is not above 0, or it or the bitmap is past the largest drawn.
pub const Error = error{InvalidSize};

/// Reuses its memory between glyphs; the `Bitmap` points into it until the next call.
pub const Rasterizer = struct {
    accumulator: raster.Accumulator = .{},
    pixels: std.ArrayList(u8) = .empty,

    pub const deinit = rasterizer.deinit;
    pub const rasterize = rasterizer.rasterize;
};

/// From font units to pixels of the bitmap: scaled, moved right by the subpixel, y down, from `origin`.
pub const Transform = struct {
    scale: f32,
    shift: f32,
    origin: [2]f32 = .{ 0, 0 },

    pub const of = outlines.of;
    pub const box = outlines.box;
};

/// Draws a contour point by point: `at` is where it is, `control` the point off the curve still without its end.
pub const Pen = struct {
    accumulator: *raster.Accumulator,
    at: [2]f32,
    control: ?[2]f32 = null,

    pub const to = pens.to;
    pub const close = pens.close;
};
