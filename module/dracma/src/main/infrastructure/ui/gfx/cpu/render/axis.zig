//! The methods of `Axis`.
const std = @import("std");

const types = @import("infrastructure/ui/gfx/cpu/render/types.zig");
const Axis = types.Axis;
const Sample = types.Sample;

pub fn of(start: i32, dest: i32, size: u32) Axis {
    return .{ .start = start, .dest = dest, .size = size };
}

/// The center of the destination pixel taken to the image, in 1/256 of a source pixel, kept inside the image.
pub fn sample(self: Axis, at: i32) Sample {
    const center = (2 * @as(i64, at - self.start) + 1) * self.size * 256;
    const position = std.math.clamp(@divFloor(center, 2 * self.dest) - 128, 0, (@as(i64, self.size) - 1) * 256);
    const first: u32 = @intCast(position >> 8);
    return .{ .first = first, .second = @min(first + 1, self.size - 1), .weight = @intCast(position & 255) };
}
