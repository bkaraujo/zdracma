//! The methods of `Surface`.
const commands = @import("infrastructure/ui/gfx/commands.zig");
const Color = commands.Color;
const Rect = commands.Rect;
const blending = @import("infrastructure/ui/gfx/cpu/surface/blending.zig");
const types = @import("infrastructure/ui/gfx/cpu/surface/types.zig");
const Ink = types.Ink;
const Premultiplied = types.Premultiplied;
const Surface = types.Surface;

pub fn rect(self: Surface) Rect {
    return .{ .x = 0, .y = 0, .w = @intCast(self.width), .h = @intCast(self.height) };
}

/// `len` pixels of row `y` from `x`; inside the surface.
pub fn row(self: Surface, x: i32, y: i32, len: usize) []u32 {
    const start = @as(usize, @intCast(y)) * self.stride + @as(usize, @intCast(x));
    return self.pixels[start..][0..len];
}

/// `area` (cut to the surface) set to `color`, with no blending.
pub fn clear(self: Surface, area: Rect, color: Color) void {
    const inside = area.intersect(self.rect());
    const value = blending.premultiply(color);
    for (0..@intCast(@max(inside.h, 0))) |dy| {
        blending.flood(self.row(inside.x, inside.y + @as(i32, @intCast(dy)), @intCast(inside.w)), value);
    }
}

/// `color` blended over the pixels from `x, y` with one coverage each; inside the surface.
pub fn blendSpan(self: Surface, x: i32, y: i32, coverage: []const u8, color: Color) void {
    const ink: Ink = .of(color);
    const opaque_value = blending.premultiply(color);
    for (self.row(x, y, coverage.len), coverage) |*pixel, amount| {
        const alpha = blending.div255(ink.a * amount);
        if (alpha == 0) continue;
        pixel.* = if (alpha == 255) opaque_value else blending.over(pixel.*, ink, alpha);
    }
}

/// `color` blended over `len` pixels from `x, y` with full coverage; an opaque one only replaces them.
/// A pixel as the one before it has the same result: most of a screen is runs of one color, and blending is slow.
pub fn blendSolid(self: Surface, x: i32, y: i32, len: usize, color: Color) void {
    const pixels = self.row(x, y, len);
    if (color.a == 255) return blending.flood(pixels, blending.premultiply(color));
    if (color.a == 0 or len == 0) return;
    const ink: Ink = .of(color);
    var below = pixels[0];
    var blended = blending.over(below, ink, ink.a);
    for (pixels) |*pixel| {
        if (pixel.* != below) {
            below = pixel.*;
            blended = blending.over(below, ink, ink.a);
        }
        pixel.* = blended;
    }
}

/// The premultiplied `pixel` blended over the one at `x, y`; inside the surface.
pub fn blendPixel(self: Surface, x: i32, y: i32, pixel: Premultiplied) void {
    const target = &self.row(x, y, 1)[0];
    const alpha = pixel >> 24;
    if (alpha == 0) return;
    target.* = if (alpha == 255) pixel else blending.over(target.*, .ofPixel(pixel), alpha);
}
