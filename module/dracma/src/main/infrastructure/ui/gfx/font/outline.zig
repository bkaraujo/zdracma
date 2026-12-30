//! A glyph's outline in font units and its rasterization: scaled, its quadratic curves cut into segments, and its
//! coverage summed by `gfx/raster.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const raster = @import("infrastructure/ui/gfx/raster.zig");

/// A point of a contour; off the curve, it is the control point of a quadratic.
pub const Point = struct { x: f32, y: f32, on: bool };

/// Contours of points in font units, y up; `contour_ends` holds the index of the last point of each.
pub const Outline = struct {
    points: std.ArrayList(Point) = .empty,
    contour_ends: std.ArrayList(u32) = .empty,
    /// Work of the `glyf` reader, kept to reuse its memory.
    flags: std.ArrayList(u8) = .empty,

    pub fn deinit(self: *Outline, gpa: Allocator) void {
        self.points.deinit(gpa);
        self.contour_ends.deinit(gpa);
        self.flags.deinit(gpa);
    }

    pub fn clear(self: *Outline) void {
        self.points.clearRetainingCapacity();
        self.contour_ends.clearRetainingCapacity();
    }
};

/// Coverage of a glyph, 0 to 255, row after row; `left` and `top` place its top left pixel from the pen, y down.
pub const Bitmap = struct { pixels: []const u8, width: u16, height: u16, left: i16, top: i16 };

/// `pixel_size`: the em in pixels, 26.6; `subpixel`: quarters of a pixel the pen is to the right.
pub const Spec = struct { units_per_em: u16, pixel_size: commands.Fixed, subpixel: u2 = 0 };

/// The em is not above 0, or it or the bitmap is past the largest drawn.
pub const Error = error{InvalidSize};

/// The largest em, in pixels.
pub const max_pixel_size = 1024;
/// The largest side of a bitmap, in pixels.
pub const max_side = 4096;

/// Reuses its memory between glyphs; the `Bitmap` points into it until the next call.
pub const Rasterizer = struct {
    accumulator: raster.Accumulator = .{},
    pixels: std.ArrayList(u8) = .empty,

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
        for (outline.contour_ends.items) |end| {
            contour(&self.accumulator, outline.points.items[start .. end + 1], transform);
            start = end + 1;
        }
        try self.pixels.resize(gpa, @as(usize, width) * height);
        self.accumulator.coverage(self.pixels.items);
        const left: i16 = @intFromFloat(box[0]);
        const top: i16 = @intFromFloat(box[1]);
        return .{ .pixels = self.pixels.items, .width = width, .height = height, .left = left, .top = top };
    }
};

/// From font units to pixels of the bitmap: scaled, moved right by the subpixel, y down, from `origin`.
const Transform = struct {
    scale: f32,
    shift: f32,
    origin: [2]f32 = .{ 0, 0 },

    fn of(spec: Spec) Transform {
        const size: f32 = @floatFromInt(spec.pixel_size);
        const units: f32 = @floatFromInt(spec.units_per_em);
        const quarters: f32 = @floatFromInt(spec.subpixel);
        return .{ .scale = size / 64 / units, .shift = quarters / 4 };
    }

    fn map(self: Transform, point: Point) [2]f32 {
        return .{ point.x * self.scale + self.shift - self.origin[0], -point.y * self.scale - self.origin[1] };
    }

    /// Left, top, right and bottom of the points, rounded out to whole pixels; null when there are none.
    fn box(self: Transform, points: []const Point) ?[4]f32 {
        if (points.len == 0) return null;
        var result: [4]f32 = .{ std.math.inf(f32), std.math.inf(f32), -std.math.inf(f32), -std.math.inf(f32) };
        for (points) |point| {
            const at = self.map(point);
            result = .{ @min(result[0], at[0]), @min(result[1], at[1]), @max(result[2], at[0]), @max(result[3], at[1]) };
        }
        return .{ @floor(result[0]), @floor(result[1]), @ceil(result[2]), @ceil(result[3]) };
    }
};

/// One contour: from its first point on the curve (or the middle of its first and last, when none is), lines between
/// points on the curve, quadratics through the ones off it, with the implied point between two off it.
fn contour(accumulator: *raster.Accumulator, points: []const Point, transform: Transform) void {
    const last = points.len - 1;
    const on = for (points, 0..) |point, index| {
        if (point.on) break index;
    } else null;
    const start = if (on) |index| transform.map(points[index]) else middle(transform.map(points[0]), transform.map(points[last]));
    const skip = if (on) |index| index + 1 else 0;
    var pen: Pen = .{ .accumulator = accumulator, .at = start };
    for (0..points.len) |n| {
        const point = points[(skip + n) % points.len];
        pen.to(transform.map(point), point.on);
    }
    pen.close(start);
}

/// Draws a contour point by point: `at` is where it is, `control` the point off the curve still without its end.
const Pen = struct {
    accumulator: *raster.Accumulator,
    at: [2]f32,
    control: ?[2]f32 = null,

    fn to(self: *Pen, point: [2]f32, on: bool) void {
        if (on) {
            self.close(point);
            return;
        }
        if (self.control) |control| {
            const between = middle(control, point);
            quadratic(self.accumulator, self.at, control, between);
            self.at = between;
        }
        self.control = point;
    }

    /// Ends the current piece, line or quadratic, at `point`, a point on the curve.
    fn close(self: *Pen, point: [2]f32) void {
        if (self.control) |control| quadratic(self.accumulator, self.at, control, point) else self.accumulator.segment(self.at, point);
        self.at = point;
        self.control = null;
    }
};

fn middle(a: [2]f32, b: [2]f32) [2]f32 {
    return .{ (a[0] + b[0]) / 2, (a[1] + b[1]) / 2 };
}

/// In as many segments as the distance of the control point asks, for an error of about a quarter of a pixel.
fn quadratic(accumulator: *raster.Accumulator, from: [2]f32, control: [2]f32, to: [2]f32) void {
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
