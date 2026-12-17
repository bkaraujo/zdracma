//! Glyph and image sources made up for the tests of the backend.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const sources = @import("infrastructure/ui/gfx/sources.zig");

/// Glyph `n` (not 0, which has no coverage) is a box of `4 + n % 5` by `6 + n % 3` pixels, with a gradient and a hole,
/// its top `height` pixels above the pen.
pub const Glyphs = struct {
    buffer: [16 * 16]u8 = undefined,
    asked: u32 = 0,

    pub fn source(self: *Glyphs) sources.GlyphSource {
        return .{ .context = self, .coverageFn = coverage };
    }

    fn coverage(context: *anyopaque, key: commands.GlyphKey) ?sources.Coverage {
        const self: *Glyphs = @ptrCast(@alignCast(context));
        self.asked += 1;
        if (key.glyph == 0) return null;
        const width: u16 = 4 + key.glyph % 5;
        const height: u16 = 6 + key.glyph % 3;
        for (0..height) |y| for (0..width) |x| {
            const border = x == 0 or y == 0 or x == width - 1 or y == height - 1;
            self.buffer[y * 16 + x] = if (border) @intCast(255 - 20 * x) else @intCast(40 * y % 256);
        };
        return .{ .pixels = &self.buffer, .width = width, .height = height, .stride = 16, .left = 0, .top = -@as(i16, @intCast(height)) };
    }
};

/// Image 1 is 4 × 4 with a translucent half; image 2 has no pixels; any other is missing.
pub const Images = struct {
    data: [16]u32 = .{
        0xFFFF0000, 0xFF00FF00, 0xFF0000FF, 0xFFFFFFFF,
        0xFF000000, 0xFFFF0000, 0xFF00FF00, 0xFF0000FF,
        0x80800000, 0x80008000, 0x80000080, 0x80808080,
        0x00000000, 0x40400000, 0x40004000, 0x40000040,
    },

    pub fn source(self: *Images) sources.ImageSource {
        return .{ .context = self, .pixelsFn = pixels };
    }

    fn pixels(context: *anyopaque, id: commands.ImageId) ?sources.ImagePixels {
        const self: *Images = @ptrCast(@alignCast(context));
        return switch (@intFromEnum(id)) {
            1 => .{ .pixels = &self.data, .width = 4, .height = 4, .stride = 4 },
            2 => .{ .pixels = &.{}, .width = 0, .height = 0, .stride = 0 },
            else => null,
        };
    }
};

/// A surface of `width` × `height` with `stride` pixels a row, all of it, excess included, set to `pattern`.
pub fn Canvas(comptime width: u32, comptime height: u32, comptime stride: u32) type {
    return struct {
        pixels: [stride * height]u32 = @splat(pattern),

        pub fn surface(self: *@This()) @import("infrastructure/ui/gfx/cpu/surface.zig").Surface {
            return .{ .pixels = &self.pixels, .width = width, .height = height, .stride = stride };
        }
    };
}

pub const pattern: u32 = 0x12345678;
