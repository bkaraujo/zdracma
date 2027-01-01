//! The functions of `gfx/cpu/surface`; the types name the ones that are their methods.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const Color = commands.Color;
const types = @import("infrastructure/ui/gfx/cpu/surface/types.zig");
const Ink = types.Ink;
const Premultiplied = types.Premultiplied;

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

pub fn of(color: Color) Ink {
    return .{ .r = to_linear[color.r], .g = to_linear[color.g], .b = to_linear[color.b], .a = color.a };
}

/// The ink of a premultiplied pixel.
pub fn ofPixel(pixel: Premultiplied) Ink {
    const a = pixel >> 24;
    return .{ .r = linear(pixel >> 16, a), .g = linear(pixel >> 8, a), .b = linear(pixel, a), .a = a };
}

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
pub fn flood(pixels: []u32, value: u32) void {
    var done: usize = @min(pixels.len, 16);
    @memset(pixels[0..done], value);
    while (done < pixels.len) {
        const count = @min(done, pixels.len - done);
        @memcpy(pixels[done..][0..count], pixels[0..count]);
        done += count;
    }
}
