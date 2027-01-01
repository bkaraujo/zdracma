//! The functions of `gfx/font/outline`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("infrastructure/ui/gfx/font/outline/types.zig");
const Outline = types.Outline;
const Pen = types.Pen;
const Point = types.Point;
const Spec = types.Spec;
const Transform = types.Transform;
const raster = @import("infrastructure/ui/gfx/raster.zig");

pub fn deinit(self: *Outline, gpa: Allocator) void {
    self.points.deinit(gpa);
    self.contour_ends.deinit(gpa);
    self.flags.deinit(gpa);
}

pub fn clear(self: *Outline) void {
    self.points.clearRetainingCapacity();
    self.contour_ends.clearRetainingCapacity();
}

pub fn of(spec: Spec) Transform {
    const size: f32 = @floatFromInt(spec.pixel_size);
    const units: f32 = @floatFromInt(spec.units_per_em);
    const quarters: f32 = @floatFromInt(spec.subpixel);
    return .{ .scale = size / 64 / units, .shift = quarters / 4 };
}

fn map(self: Transform, point: Point) [2]f32 {
    return .{ point.x * self.scale + self.shift - self.origin[0], -point.y * self.scale - self.origin[1] };
}

/// Left, top, right and bottom of the points, rounded out to whole pixels; null when there are none.
pub fn box(self: Transform, points: []const Point) ?[4]f32 {
    if (points.len == 0) return null;
    var result: [4]f32 = .{ std.math.inf(f32), std.math.inf(f32), -std.math.inf(f32), -std.math.inf(f32) };
    for (points) |point| {
        const at = map(self, point);
        result = .{ @min(result[0], at[0]), @min(result[1], at[1]), @max(result[2], at[0]), @max(result[3], at[1]) };
    }
    return .{ @floor(result[0]), @floor(result[1]), @ceil(result[2]), @ceil(result[3]) };
}

/// One contour: from its first point on the curve (or the middle of its first and last, when none is), lines between
/// points on the curve, quadratics through the ones off it, with the implied point between two off it.
pub fn contour(accumulator: *raster.Accumulator, points: []const Point, transform: Transform) void {
    const last = points.len - 1;
    const on = for (points, 0..) |point, index| {
        if (point.on) break index;
    } else null;
    const start = if (on) |index| map(transform, points[index]) else middle(map(transform, points[0]), map(transform, points[last]));
    const skip = if (on) |index| index + 1 else 0;
    var pen: Pen = .{ .accumulator = accumulator, .at = start };
    for (0..points.len) |n| {
        const point = points[(skip + n) % points.len];
        pen.to(map(transform, point), point.on);
    }
    pen.close(start);
}

pub fn middle(a: [2]f32, b: [2]f32) [2]f32 {
    return .{ (a[0] + b[0]) / 2, (a[1] + b[1]) / 2 };
}

/// In as many segments as the distance of the control point asks, for an error of about a quarter of a pixel.
pub fn quadratic(accumulator: *raster.Accumulator, from: [2]f32, control: [2]f32, to: [2]f32) void {
    const dx = from[0] - 2 * control[0] + to[0];
    const dy = from[1] - 2 * control[1] + to[1];
    const steps: u32 = @intFromFloat(@min(1 + @floor(@sqrt(@sqrt(3 * (dx * dx + dy * dy)))), 64));
    const count: f32 = @floatFromInt(steps);
    var at = from;
    for (1..steps + 1) |n| {
        const t = @as(f32, @floatFromInt(n)) / count;
        const u = 1 - t;
        const point: [2]f32 = .{
            u * u * from[0] + 2 * u * t * control[0] + t * t * to[0],
            u * u * from[1] + 2 * u * t * control[1] + t * t * to[1],
        };
        accumulator.segment(at, point);
        at = point;
    }
}
