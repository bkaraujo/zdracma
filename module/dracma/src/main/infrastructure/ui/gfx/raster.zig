//! Coverage of closed outlines by signed area (the algorithm of font-rs): each segment adds, to the cells it crosses,
//! how much of each cell lies to its right; the running sum along the rows is the winding coverage of each pixel.
//! In `f32` with no fused multiply-add, so the same input gives the same pixels on every target.
const std = @import("std");
const Allocator = std.mem.Allocator;

/// The cells of a bitmap, row after row, with two more at the end for what the last row spills; reused between glyphs.
pub const Accumulator = struct {
    cells: std.ArrayList(f32) = .empty,
    width: u32 = 0,
    height: u32 = 0,

    pub fn deinit(self: *Accumulator, gpa: Allocator) void {
        self.cells.deinit(gpa);
    }

    /// Zeroed cells for `width` × `height` pixels; allocates only to grow.
    pub fn reset(self: *Accumulator, gpa: Allocator, width: u32, height: u32) !void {
        try self.cells.resize(gpa, @as(usize, width) * height + 2);
        @memset(self.cells.items, 0);
        self.width = width;
        self.height = height;
    }

    /// A segment of the outline, in pixels; its points are clamped to the accumulator.
    pub fn segment(self: *Accumulator, from: [2]f32, to: [2]f32) void {
        const a = self.clamp(from);
        const b = self.clamp(to);
        if (a[1] == b[1]) return;
        const down = a[1] < b[1];
        const top = if (down) a else b;
        const bottom = if (down) b else a;
        const direction: f32 = if (down) 1 else -1;
        const slope = (bottom[0] - top[0]) / (bottom[1] - top[1]);
        var x = top[0];
        var y: u32 = @intFromFloat(@floor(top[1]));
        const last: u32 = @intFromFloat(@ceil(bottom[1]));
        while (y < last) : (y += 1) {
            const fy: f32 = @floatFromInt(y);
            const dy = @min(fy + 1, bottom[1]) - @max(fy, top[1]);
            const next = x + slope * dy;
            self.row(@as(usize, y) * self.width, x, next, dy * direction);
            x = next;
        }
    }

    fn clamp(self: *const Accumulator, point: [2]f32) [2]f32 {
        const width: f32 = @floatFromInt(self.width);
        const height: f32 = @floatFromInt(self.height);
        return .{ std.math.clamp(point[0], 0, width), std.math.clamp(point[1], 0, height) };
    }

    /// The part of a segment within one row, from `x` to `next`, of height `d` with its sign; kept within the row,
    /// which rounding can leave by a hair.
    fn row(self: *Accumulator, start: usize, x: f32, next: f32, d: f32) void {
        const cells = self.cells.items[start..];
        const width: f32 = @floatFromInt(self.width);
        const x0 = std.math.clamp(@min(x, next), 0, width);
        const x1 = std.math.clamp(@max(x, next), 0, width);
        const floor0 = @floor(x0);
        const ceil1 = @ceil(x1);
        const index0: usize = @intFromFloat(floor0);
        const index1: usize = @intFromFloat(ceil1);
        if (index1 <= index0 + 1) {
            const middle = 0.5 * (x0 + x1) - floor0;
            cells[index0] += d - d * middle;
            cells[index0 + 1] += d * middle;
            return;
        }
        const s = 1 / (x1 - x0);
        const f0 = x0 - floor0;
        const first = 0.5 * s * (1 - f0) * (1 - f0);
        const f1 = x1 - ceil1 + 1;
        const end = 0.5 * s * f1 * f1;
        cells[index0] += d * first;
        var area = first;
        for (index0 + 1..index1 - 1) |index| {
            const covered = s * (@as(f32, @floatFromInt(index - index0)) + 0.5 - f0);
            cells[index] += d * (covered - area);
            area = covered;
        }
        cells[index1 - 1] += d * (1 - end - area);
        cells[index1] += d * end;
    }

    /// The coverage of each pixel, row after row, 0 to 255: the running sum of the cells, in absolute value, at most 1.
    pub fn coverage(self: *const Accumulator, out: []u8) void {
        var sum: f32 = 0;
        for (out, self.cells.items[0..out.len]) |*pixel, cell| {
            sum += cell;
            pixel.* = @intFromFloat(@min(@abs(sum), 1) * 255 + 0.5);
        }
    }
};
