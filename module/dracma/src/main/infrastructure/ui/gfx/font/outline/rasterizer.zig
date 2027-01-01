//! The methods of `Rasterizer`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("infrastructure/ui/gfx/font/outline/types.zig");
const Bitmap = types.Bitmap;
const Outline = types.Outline;
const Rasterizer = types.Rasterizer;
const Spec = types.Spec;
const Transform = types.Transform;

/// The largest em, in pixels.
pub const max_pixel_size = 1024;
/// The largest side of a bitmap, in pixels.
pub const max_side = 4096;

pub fn deinit(self: *Rasterizer, gpa: Allocator) void {
    self.accumulator.deinit(gpa);
    self.pixels.deinit(gpa);
}

/// Allocates only to grow. An outline with no points gives an empty bitmap.
pub fn rasterize(self: *Rasterizer, gpa: Allocator, outline: *const Outline, spec: Spec) !Bitmap {
    if (spec.pixel_size <= 0 or spec.pixel_size > max_pixel_size * 64) return error.InvalidSize;
    var transform: Transform = .of(spec);
    const box = transform.box(outline.points.items) orelse return .{ .pixels = &.{}, .width = 0, .height = 0, .left = 0, .top = 0 };
    if (box[2] - box[0] > max_side or box[3] - box[1] > max_side) return error.InvalidSize;
    const width: u16 = @intFromFloat(box[2] - box[0]);
    const height: u16 = @intFromFloat(box[3] - box[1]);
    transform.origin = .{ box[0], box[1] };
    try self.accumulator.reset(gpa, width, height);
    var start: usize = 0;

    const outlines = @import("infrastructure/ui/gfx/font/outline/outline.zig");
    for (outline.contour_ends.items) |end| {
        outlines.contour(&self.accumulator, outline.points.items[start .. end + 1], transform);
        start = end + 1;
    }
    try self.pixels.resize(gpa, @as(usize, width) * height);
    self.accumulator.coverage(self.pixels.items);
    const left: i16 = @intFromFloat(box[0]);
    const top: i16 = @intFromFloat(box[1]);
    return .{ .pixels = self.pixels.items, .width = width, .height = height, .left = left, .top = top };
}
