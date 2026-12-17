const std = @import("std");
const gpa = std.testing.allocator;
const equal = std.testing.expectEqual;

const outlines = @import("infrastructure/ui/gfx/font/outline.zig");
const Point = outlines.Point;

/// One pixel a font unit: an em of 16 units at 16 pixels.
const one: outlines.Spec = .{ .units_per_em = 16, .pixel_size = 16 * 64 };

const Glyph = struct {
    outline: outlines.Outline = .{},
    rasterizer: outlines.Rasterizer = .{},

    fn deinit(self: *Glyph) void {
        self.outline.deinit(gpa);
        self.rasterizer.deinit(gpa);
    }

    fn contour(self: *Glyph, points: []const Point) !void {
        try self.outline.points.appendSlice(gpa, points);
        try self.outline.contour_ends.append(gpa, @intCast(self.outline.points.items.len - 1));
    }

    fn rasterize(self: *Glyph, spec: outlines.Spec) !outlines.Bitmap {
        return self.rasterizer.rasterize(gpa, &self.outline, spec);
    }
};

fn on(x: f32, y: f32) Point {
    return .{ .x = x, .y = y, .on = true };
}

fn off(x: f32, y: f32) Point {
    return .{ .x = x, .y = y, .on = false };
}

test "a square covers its pixels; half a pixel to the right, half of the edge ones" {
    var glyph: Glyph = .{};
    defer glyph.deinit();
    try glyph.contour(&.{ on(0, 0), on(4, 0), on(4, 4), on(0, 4) });
    const whole = try glyph.rasterize(one);
    try equal(@as(u16, 4), whole.width);
    try equal(@as(u16, 4), whole.height);
    try equal(@as(i16, 0), whole.left);
    try equal(@as(i16, -4), whole.top);
    for (whole.pixels) |pixel| try equal(@as(u8, 255), pixel);
    var shifted = one;
    shifted.subpixel = 2;
    const half = try glyph.rasterize(shifted);
    try equal(@as(u16, 5), half.width);
    try std.testing.expectEqualSlices(u8, &.{ 128, 255, 255, 255, 128 }, half.pixels[0..5]);
}

test "the same square in the other direction, and as a contour that starts off the curve" {
    var glyph: Glyph = .{};
    defer glyph.deinit();
    try glyph.contour(&.{ on(0, 4), on(4, 4), on(4, 0), on(0, 0) });
    const reverse = try glyph.rasterize(one);
    for (reverse.pixels) |pixel| try equal(@as(u8, 255), pixel);
    glyph.outline.clear();
    // Off points with no point on the curve between them: the corners of a circle of radius 4 around (4, 4).
    try glyph.contour(&.{ off(0, 0), off(8, 0), off(8, 8), off(0, 8) });
    const circle = try glyph.rasterize(one);
    try equal(@as(u16, 8), circle.width);
    try equal(@as(u8, 255), circle.pixels[3 * 8 + 4]);
    try equal(@as(u8, 0), circle.pixels[0]);
    glyph.outline.clear();
    try glyph.contour(&.{ off(4, 0), on(8, 4), off(8, 8), on(0, 8), on(0, 4) });
    const mixed = try glyph.rasterize(one);
    try equal(@as(u8, 255), mixed.pixels[2 * 8 + 2]);
}

test "sizes out of range and an empty outline" {
    var glyph: Glyph = .{};
    defer glyph.deinit();
    const empty = try glyph.rasterize(one);
    try equal(@as(u16, 0), empty.width);
    try std.testing.expectError(error.InvalidSize, glyph.rasterize(.{ .units_per_em = 16, .pixel_size = 0 }));
    try std.testing.expectError(error.InvalidSize, glyph.rasterize(.{ .units_per_em = 16, .pixel_size = 1025 * 64 }));
    try glyph.contour(&.{ on(0, 0), on(200, 0), on(200, 1) });
    try std.testing.expectError(error.InvalidSize, glyph.rasterize(.{ .units_per_em = 16, .pixel_size = 1024 * 64 }));
    glyph.outline.clear();
    try glyph.contour(&.{ on(0, 0), on(1, 0), on(1, 200) });
    try std.testing.expectError(error.InvalidSize, glyph.rasterize(.{ .units_per_em = 16, .pixel_size = 1024 * 64 }));
}

test "Liberation Sans: the A at 16 px" {
    const fonts = @import("infrastructure/ui/gfx/font/font.zig");

    const embedded = @import("infrastructure/ui/gfx/font/embedded.zig");
    const font: fonts.Font = try .parse(embedded.regular);
    var glyph: Glyph = .{};
    defer glyph.deinit();
    try font.outline(gpa, font.glyphIndex('A'), &glyph.outline);
    const bitmap = try glyph.rasterize(.{ .units_per_em = font.units_per_em, .pixel_size = 16 * 64 });
    try equal(@as(u16, 11), bitmap.width);
    try equal(@as(u16, 12), bitmap.height);
    try equal(@as(i16, -12), bitmap.top);
}
