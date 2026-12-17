const std = @import("std");
const gpa = std.testing.allocator;

const raster = @import("infrastructure/ui/gfx/raster.zig");

/// Coverage of a polygon in an accumulator of `width` × `height`.
fn polygon(width: u32, height: u32, points: []const [2]f32, out: []u8) !void {
    var accumulator: raster.Accumulator = .{};
    defer accumulator.deinit(gpa);
    try accumulator.reset(gpa, width, height);
    for (points, 0..) |point, n| accumulator.segment(point, points[(n + 1) % points.len]);
    accumulator.coverage(out);
}

fn total(pixels: []const u8) u32 {
    var sum: u32 = 0;
    for (pixels) |pixel| sum += pixel;
    return sum;
}

test "an aligned square covers its pixels whole, in either direction" {
    var out: [16]u8 = undefined;
    const square = [_][2]f32{ .{ 1, 1 }, .{ 3, 1 }, .{ 3, 3 }, .{ 1, 3 } };
    const expected = [16]u8{ 0, 0, 0, 0, 0, 255, 255, 0, 0, 255, 255, 0, 0, 0, 0, 0 };
    try polygon(4, 4, &square, &out);
    try std.testing.expectEqualSlices(u8, &expected, &out);
    const reverse = [_][2]f32{ .{ 1, 1 }, .{ 1, 3 }, .{ 3, 3 }, .{ 3, 1 } };
    try polygon(4, 4, &reverse, &out);
    try std.testing.expectEqualSlices(u8, &expected, &out);
}

test "half a pixel is 128; two outlines on top of each other do not pass 255" {
    var out: [4]u8 = undefined;
    try polygon(2, 2, &.{ .{ 0.5, 0 }, .{ 2, 0 }, .{ 2, 2 }, .{ 0.5, 2 } }, &out);
    try std.testing.expectEqualSlices(u8, &.{ 128, 255, 128, 255 }, &out);
    var accumulator: raster.Accumulator = .{};
    defer accumulator.deinit(gpa);
    try accumulator.reset(gpa, 2, 2);
    for (0..2) |_| {
        const square = [_][2]f32{ .{ 0, 0 }, .{ 2, 0 }, .{ 2, 2 }, .{ 0, 2 } };
        for (square, 0..) |point, n| accumulator.segment(point, square[(n + 1) % 4]);
    }
    accumulator.coverage(&out);
    try std.testing.expectEqualSlices(u8, &.{ 255, 255, 255, 255 }, &out);
}

test "triangles with steep and shallow edges cover their area" {
    var out: [64]u8 = undefined;
    // Half of the 8 × 8 square: edges that cross one, two and many cells of a row.
    try polygon(8, 8, &.{ .{ 0, 0 }, .{ 8, 8 }, .{ 0, 8 } }, &out);
    try std.testing.expectApproxEqAbs(@as(f32, 32 * 255), @as(f32, @floatFromInt(total(&out))), 64);
    try polygon(8, 8, &.{ .{ 0, 0 }, .{ 8, 1 }, .{ 0, 2 } }, &out);
    try std.testing.expectApproxEqAbs(@as(f32, 8 * 255), @as(f32, @floatFromInt(total(&out))), 32);
    try polygon(8, 8, &.{ .{ 0.25, 0 }, .{ 2.75, 1 }, .{ 0.25, 1 } }, &out);
    try std.testing.expectApproxEqAbs(@as(f32, 1.25 * 255), @as(f32, @floatFromInt(total(&out))), 8);
}

test "points outside are clamped; a horizontal segment adds nothing" {
    var out: [4]u8 = undefined;
    try polygon(2, 2, &.{ .{ -5, -5 }, .{ 9, -5 }, .{ 9, 9 }, .{ -5, 9 } }, &out);
    try std.testing.expectEqualSlices(u8, &.{ 255, 255, 255, 255 }, &out);
    try polygon(2, 2, &.{ .{ 0, 1 }, .{ 2, 1 } }, &out);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 0 }, &out);
}
