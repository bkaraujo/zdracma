//! The functions of `gfx/cpu/shapes`; the types name the ones that are their methods.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const Color = commands.Color;
const Rect = commands.Rect;
const types = @import("infrastructure/ui/gfx/cpu/shapes/types.zig");
const Band = types.Band;
const Pen = types.Pen;
const Ring = types.Ring;
const Rounded = types.Rounded;
const surfaces = @import("infrastructure/ui/gfx/cpu/surface.zig");
const Surface = surfaces.Surface;

/// Coverages computed in one go.
const chunk = 256;

pub fn of(rect: Rect, radius: f32) Rounded {
    return .{
        .left = @floatFromInt(rect.x),
        .top = @floatFromInt(rect.y),
        .right = @floatFromInt(rect.right()),
        .bottom = @floatFromInt(rect.bottom()),
        .radius = @max(radius, 0.5),
    };
}

/// 0..1 of the pixel whose center is `x, y`.
pub fn at(self: Rounded, x: f32, y: f32) f32 {
    const cx = std.math.clamp(x, self.left + self.radius, self.right - self.radius);
    const cy = std.math.clamp(y, self.top + self.radius, self.bottom - self.radius);
    const distance = @sqrt((x - cx) * (x - cx) + (y - cy) * (y - cy));
    return std.math.clamp(self.radius + 0.5 - distance, 0, 1);
}

pub fn pixels(value: commands.Fixed) f32 {
    return @as(f32, @floatFromInt(value)) / 64.0;
}

pub fn fill(surface: Surface, area: Rect, value: commands.Fill) void {
    if (value.radius == 0) return solid(surface, area, value.color);
    const shape: Rounded = .of(value.rect, @floatFromInt(value.radius));
    // The corners only reach `radius` pixels in from each side: the middle of every row is whole.
    const middle = [2]i32{ value.rect.x + value.radius, @as(i32, @intCast(value.rect.right())) - value.radius };
    for (0..rows(area)) |dy| spans(.{ .surface = surface, .color = value.color }, area, area.y + @as(i32, @intCast(dy)), middle, shape);
}

/// The border, drawn inside the rectangle.
pub fn border(surface: Surface, area: Rect, value: commands.Border) void {
    const radius: f32 = @floatFromInt(value.radius);
    const width: i32 = value.width;
    const inner_rect = value.rect.outset(-width);
    const shape: Ring = .{ .outer = .of(value.rect, radius), .inner = .of(inner_rect, @max(radius - @as(f32, @floatFromInt(width)), 0)) };
    const band = width + value.radius;
    for (0..rows(area)) |dy| {
        const y = area.y + @as(i32, @intCast(dy));
        // Between the inner corners, the inside of the row is left as it is.
        const between = y >= value.rect.y + band and y < value.rect.bottom() - band;
        const hole: [2]i32 = if (between) .{ value.rect.x + band, @as(i32, @intCast(value.rect.right())) - band } else .{ 0, 0 };
        covered(.{ .surface = surface, .color = value.color }, area, y, hole, shape);
    }
}

pub fn line(surface: Surface, clip: Rect, value: commands.Line) void {
    const area = clip.intersect(commands.lineBounds(value));
    const shape: Band = .of(value);
    for (0..rows(area)) |dy| covered(.{ .surface = surface, .color = value.color }, area, area.y + @as(i32, @intCast(dy)), .{ 0, 0 }, shape);
}

fn solid(surface: Surface, area: Rect, color: Color) void {
    for (0..rows(area)) |dy| surface.blendSolid(area.x, area.y + @as(i32, @intCast(dy)), @intCast(area.w), color);
}

fn rows(area: Rect) usize {
    return @intCast(@max(area.h, 0));
}

/// Row `y` of `area`: computed outside `middle`, whole inside it.
fn spans(pen: Pen, area: Rect, y: i32, middle: [2]i32, shape: anytype) void {
    const end: i32 = @intCast(area.right());
    const start = std.math.clamp(middle[0], area.x, end);
    const stop = std.math.clamp(middle[1], start, end);
    computed(pen, .{ area.x, start }, y, shape);
    pen.surface.blendSolid(start, y, @intCast(stop - start), pen.color);
    computed(pen, .{ stop, end }, y, shape);
}

/// Row `y` of `area`, computed outside `hole`, untouched inside it.
fn covered(pen: Pen, area: Rect, y: i32, hole: [2]i32, shape: anytype) void {
    const end: i32 = @intCast(area.right());
    const start = std.math.clamp(hole[0], area.x, end);
    const stop = std.math.clamp(hole[1], start, end);
    computed(pen, .{ area.x, start }, y, shape);
    computed(pen, .{ stop, end }, y, shape);
}

/// The pixels from `range[0]` to `range[1]` of row `y`, by the coverage of `shape` at their centers.
fn computed(pen: Pen, range: [2]i32, y: i32, shape: anytype) void {
    var coverage: [chunk]u8 = undefined;
    var x = range[0];
    const center_y = @as(f32, @floatFromInt(y)) + 0.5;
    while (x < range[1]) {
        const count: usize = @intCast(@min(range[1] - x, chunk));
        for (coverage[0..count], 0..) |*amount, index| {
            const center_x = @as(f32, @floatFromInt(x + @as(i32, @intCast(index)))) + 0.5;
            amount.* = @intFromFloat(@round(shape.at(center_x, center_y) * 255));
        }
        pen.surface.blendSpan(x, y, coverage[0..count], pen.color);
        x += @intCast(count);
    }
}
