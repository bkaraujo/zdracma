//! The buffer a frame is drawn into: `0xAARRGGBB` premultiplied, in sRGB, in the native byte order (B, G, R, A on
//! little-endian), which is `WL_SHM_FORMAT_ARGB8888` and the 32-bit DIB of Win32. Blending is `src-over` in linear
//! light: the colors go to linear by table, are mixed there with the alpha and the coverage, and come back to sRGB.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const Color = commands.Color;
const Rect = commands.Rect;

/// `0xAARRGGBB`, premultiplied.
pub const Premultiplied = u32;

/// `x / 255`, rounded, for `x` up to 255 · 255 and a bit more.
pub fn div255(x: u32) u32 {
    return (x + 128 + ((x + 128) >> 8)) >> 8;
}

pub fn premultiply(color: Color) Premultiplied {
    const a: u32 = color.a;
    return a << 24 | div255(color.r * a) << 16 | div255(color.g * a) << 8 | div255(color.b * a);
}

/// The exponent that stands for the curve of sRGB in `to_linear`.
const gamma = 2.2;

/// sRGB 8 bits → linear 16 bits.
pub const to_linear: [256]u16 = table: {
    @setEvalBranchQuota(100_000);
    var result: [256]u16 = undefined;
    for (&result, 0..) |*entry, index| {
        const value: f64 = @as(f64, @floatFromInt(index)) / 255.0;
        entry.* = @intFromFloat(@round(std.math.pow(f64, value, gamma) * 65535.0));
    }
    break :table result;
};

/// Linear 16 bits → sRGB 8 bits: the nearest value of `to_linear`. In rows, filled by runs: each write to an array at
/// compile time costs its whole length, many seconds with one of 65536.
pub const to_srgb: [65536]u8 = table: {
    @setEvalBranchQuota(100_000);
    var rows: [256][256]u8 = undefined;
    var value: usize = 0;
    for (&rows, 0..) |*row, high| {
        var filled: [256]u8 = undefined;
        var at: usize = 0;
        while (at < filled.len) {
            // The first light nearer to the next value.
            const next = if (value == 255) 65536 else (@as(usize, to_linear[value]) + to_linear[value + 1]) / 2 + 1;
            const end = @min(filled.len, next -| high * 256);
            if (end > at) @memset(filled[at..end], value);
            at = @max(at, end);
            if (at < filled.len) value += 1;
        }
        row.* = filled;
    }
    break :table @bitCast(rows);
};

/// A color in linear light, 16 bits a channel, not premultiplied; alpha 0..255.
pub const Ink = struct {
    r: u32,
    g: u32,
    b: u32,
    a: u32,

    pub fn of(color: Color) Ink {
        return .{ .r = to_linear[color.r], .g = to_linear[color.g], .b = to_linear[color.b], .a = color.a };
    }

    /// The ink of a premultiplied pixel.
    pub fn ofPixel(pixel: Premultiplied) Ink {
        const a = pixel >> 24;
        return .{ .r = linear(pixel >> 16, a), .g = linear(pixel >> 8, a), .b = linear(pixel, a), .a = a };
    }
};

/// The linear value of the channel in the low byte of `pixel`, premultiplied by `alpha`.
fn linear(pixel: u32, alpha: u32) u32 {
    const straight = @min(255, (pixel & 0xFF) * 255 / @max(alpha, 1));
    return to_linear[straight];
}

/// `ink`, at `alpha` (0..255: its own alpha times the coverage), over `dst`.
pub fn over(dst: Premultiplied, ink: Ink, alpha: u32) Premultiplied {
    const below = Ink.ofPixel(dst);
    // Weights in 1/255²: the source's and what shows through of the destination.
    const top: u64 = alpha * 255;
    const through: u64 = below.a * (255 - alpha);
    const total = @max(top + through, 1);
    const out_alpha: u32 = @intCast((total + 127) / 255);
    // One channel mixed by the weights (source, destination and their sum), back to sRGB and premultiplied.
    const mix = struct {
        fn channel(src: u32, under: u32, weights: [3]u64, coverage: u32) u32 {
            const value = (src * weights[0] + under * weights[1]) / weights[2];
            return div255(@as(u32, to_srgb[@intCast(value)]) * coverage);
        }
    };
    const weights = [3]u64{ top, through, total };
    return out_alpha << 24 |
        mix.channel(ink.r, below.r, weights, out_alpha) << 16 |
        mix.channel(ink.g, below.g, weights, out_alpha) << 8 |
        mix.channel(ink.b, below.b, weights, out_alpha);
}

/// All of `pixels` set to `value`: a few, then copies of what is set, twice as many each time. A `@memset` of words is a
/// loop in the compiler's own backend, several times slower.
fn flood(pixels: []u32, value: u32) void {
    var done: usize = @min(pixels.len, 16);
    @memset(pixels[0..done], value);
    while (done < pixels.len) {
        const count = @min(done, pixels.len - done);
        @memcpy(pixels[done..][0..count], pixels[0..count]);
        done += count;
    }
}

/// Pixels, `width` × `height`, `stride` pixels apart from one row to the next; the excess of a row is never touched.
pub const Surface = struct {
    pixels: []u32,
    width: u32,
    height: u32,
    stride: u32,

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
        const value = premultiply(color);
        for (0..@intCast(@max(inside.h, 0))) |dy| {
            flood(self.row(inside.x, inside.y + @as(i32, @intCast(dy)), @intCast(inside.w)), value);
        }
    }

    /// `color` blended over the pixels from `x, y` with one coverage each; inside the surface.
    pub fn blendSpan(self: Surface, x: i32, y: i32, coverage: []const u8, color: Color) void {
        const ink: Ink = .of(color);
        const opaque_value = premultiply(color);
        for (self.row(x, y, coverage.len), coverage) |*pixel, amount| {
            const alpha = div255(ink.a * amount);
            if (alpha == 0) continue;
            pixel.* = if (alpha == 255) opaque_value else over(pixel.*, ink, alpha);
        }
    }

    /// `color` blended over `len` pixels from `x, y` with full coverage; an opaque one only replaces them.
    /// A pixel as the one before it has the same result: most of a screen is runs of one color, and blending is slow.
    pub fn blendSolid(self: Surface, x: i32, y: i32, len: usize, color: Color) void {
        const pixels = self.row(x, y, len);
        if (color.a == 255) return flood(pixels, premultiply(color));
        if (color.a == 0 or len == 0) return;
        const ink: Ink = .of(color);
        var below = pixels[0];
        var blended = over(below, ink, ink.a);
        for (pixels) |*pixel| {
            if (pixel.* != below) {
                below = pixel.*;
                blended = over(below, ink, ink.a);
            }
            pixel.* = blended;
        }
    }

    /// The premultiplied `pixel` blended over the one at `x, y`; inside the surface.
    pub fn blendPixel(self: Surface, x: i32, y: i32, pixel: Premultiplied) void {
        const target = &self.row(x, y, 1)[0];
        const alpha = pixel >> 24;
        if (alpha == 0) return;
        target.* = if (alpha == 255) pixel else over(target.*, .ofPixel(pixel), alpha);
    }
};
