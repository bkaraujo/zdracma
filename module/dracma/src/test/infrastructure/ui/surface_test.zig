const std = @import("std");
const equal = std.testing.expectEqual;

const Color = @import("infrastructure/ui/gfx/commands.zig").Color;
const surfaces = @import("infrastructure/ui/gfx/cpu/surface.zig");
const fake = @import("support/fake.zig");

const white: Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };
const black: Color = .{ .r = 0, .g = 0, .b = 0, .a = 255 };
const red_half: Color = .{ .r = 255, .g = 0, .b = 0, .a = 128 };

test "div255 rounds" {
    for (0..255 * 255 + 1) |x| {
        const exact = (@as(f64, @floatFromInt(x)) / 255.0);
        try equal(@as(u32, @intFromFloat(@round(exact))), surfaces.div255(@intCast(x)));
    }
}

test "premultiply" {
    try equal(@as(u32, 0xFFFFFFFF), surfaces.premultiply(white));
    try equal(@as(u32, 0x80800000), surfaces.premultiply(red_half));
    try equal(@as(u32, 0), surfaces.premultiply(.{ .r = 9, .g = 9, .b = 9, .a = 0 }));
}

test "the gamma tables go and come back" {
    try equal(@as(u16, 0), surfaces.to_linear[0]);
    try equal(@as(u16, 65535), surfaces.to_linear[255]);
    // 1 is too dark to tell from 0 in 16 bits.
    try equal(@as(u16, 0), surfaces.to_linear[1]);
    for (2..256) |value| try equal(@as(u8, @intCast(value)), surfaces.to_srgb[surfaces.to_linear[value]]);
}

test "clear stays inside the surface and the stride" {
    var canvas: fake.Canvas(4, 3, 6) = .{};
    const surface = canvas.surface();
    surface.clear(.{ .x = -2, .y = 1, .w = 10, .h = 10 }, white);
    for (canvas.pixels, 0..) |pixel, index| {
        const inside = index / 6 >= 1 and index % 6 < 4;
        try equal(if (inside) @as(u32, 0xFFFFFFFF) else fake.pattern, pixel);
    }
}

test "blending a span: none, whole and in between" {
    var canvas: fake.Canvas(4, 1, 4) = .{};
    const surface = canvas.surface();
    surface.clear(surface.rect(), white);
    surface.blendSpan(0, 0, &.{ 0, 255, 128 }, black);
    try equal([4]u32{ 0xFFFFFFFF, 0xFF000000, 0xFFBABABA, 0xFFFFFFFF }, canvas.pixels);
}

test "over a transparent pixel gives the color premultiplied" {
    var canvas: fake.Canvas(2, 1, 2) = .{ .pixels = .{ 0, 0 } };
    const surface = canvas.surface();
    surface.blendSpan(0, 0, &.{255}, red_half);
    surface.blendSolid(1, 0, 1, red_half);
    try equal([2]u32{ 0x80800000, 0x80800000 }, canvas.pixels);
}

test "a solid span replaces when opaque and blends when not" {
    var canvas: fake.Canvas(3, 1, 3) = .{};
    const surface = canvas.surface();
    surface.blendSolid(0, 0, 3, white);
    try equal([3]u32{ 0xFFFFFFFF, 0xFFFFFFFF, 0xFFFFFFFF }, canvas.pixels);
    surface.blendSolid(1, 0, 1, .{ .r = 0, .g = 0, .b = 0, .a = 128 });
    try equal([3]u32{ 0xFFFFFFFF, 0xFFBABABA, 0xFFFFFFFF }, canvas.pixels);
}

test "a solid span over pixels of several colors blends each as alone; a clear color or no pixel changes nothing" {
    const below = [5]u32{ 0xFFFFFFFF, 0xFFFFFFFF, 0xFF142878, 0, 0xFFFFFFFF };
    var together: fake.Canvas(5, 1, 5) = .{ .pixels = below };
    var alone: fake.Canvas(5, 1, 5) = .{ .pixels = below };
    together.surface().blendSolid(0, 0, 5, red_half);
    for (0..5) |x| alone.surface().blendSolid(@intCast(x), 0, 1, red_half);
    try equal(alone.pixels, together.pixels);
    try equal(together.pixels[0], together.pixels[4]);
    together.surface().blendSolid(0, 0, 0, red_half);
    together.surface().blendSolid(0, 0, 5, .{ .r = 9, .g = 9, .b = 9, .a = 0 });
    try equal(alone.pixels, together.pixels);
}

test "a long opaque span is whole, and nothing past it" {
    var canvas: fake.Canvas(60, 1, 60) = .{ .pixels = @splat(7) };
    canvas.surface().blendSolid(1, 0, 57, black);
    for (canvas.pixels, 0..) |pixel, x| try equal(@as(u32, if (x >= 1 and x < 58) 0xFF000000 else 7), pixel);
}

test "blending a premultiplied pixel" {
    var canvas: fake.Canvas(3, 1, 3) = .{};
    const surface = canvas.surface();
    surface.clear(surface.rect(), white);
    surface.blendPixel(0, 0, 0);
    surface.blendPixel(1, 0, 0xFF000000);
    surface.blendPixel(2, 0, 0x80000000);
    try equal([3]u32{ 0xFFFFFFFF, 0xFF000000, 0xFFBABABA }, canvas.pixels);
}
