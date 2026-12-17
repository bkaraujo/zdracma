const std = @import("std");
const gpa = std.testing.allocator;
const equal = std.testing.expectEqual;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const embedded = @import("infrastructure/ui/gfx/font/embedded.zig");
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const cache = @import("infrastructure/ui/gfx/glyphs.zig");

fn key(font: u8, glyph: u16, size: u16) commands.GlyphKey {
    return .{ .font = @enumFromInt(font), .glyph = glyph, .size = size * 64, .scale = 120, .subpixel = 0 };
}

test "a glyph is rasterized once, then comes from the atlas" {
    const list = [_]fonts.Font{try .parse(embedded.regular)};
    var glyphs: cache.Glyphs = try .init(gpa, &list, 64, 64);
    defer glyphs.deinit();
    glyphs.beginFrame();
    const first = glyphs.coverage(key(0, 36, 16)).?;
    const second = glyphs.coverage(key(0, 36, 16)).?;
    try equal(@as(u32, 1), glyphs.rasterized);
    try equal(first.pixels.ptr, second.pixels.ptr);
    try equal(@as(u16, 64), second.stride);
    try equal(@as(u16, 0), glyphs.coverage(key(0, 3, 16)).?.width);
}

test "a font or glyph that is not there gives nothing" {
    const list = [_]fonts.Font{try .parse(embedded.regular)};
    var glyphs: cache.Glyphs = try .init(gpa, &list, 64, 64);
    defer glyphs.deinit();
    try equal(@as(?@import("infrastructure/ui/gfx/sources.zig").Coverage, null), glyphs.coverage(key(1, 36, 16)));
    try equal(@as(?@import("infrastructure/ui/gfx/sources.zig").Coverage, null), glyphs.coverage(key(0, 9999, 16)));
}

test "a glyph larger than the atlas is drawn from the rasterizer, not kept" {
    const list = [_]fonts.Font{try .parse(embedded.regular)};
    var glyphs: cache.Glyphs = try .init(gpa, &list, 16, 16);
    defer glyphs.deinit();
    glyphs.beginFrame();
    const large = glyphs.coverage(key(0, 36, 40)).?;
    try equal(large.width, large.stride);
    _ = glyphs.coverage(key(0, 36, 40)).?;
    try equal(@as(u32, 2), glyphs.rasterized);
}

fn draw(allocator: std.mem.Allocator) !void {
    const list = [_]fonts.Font{try .parse(embedded.regular)};
    var glyphs: cache.Glyphs = try .init(allocator, &list, 32, 32);
    defer glyphs.deinit();
    glyphs.beginFrame();
    for ([_]u16{ 36, 53, 7 }) |glyph| {
        if (glyphs.coverage(key(0, glyph, 12)) == null) return error.OutOfMemory;
    }
}

test "out of memory gives no glyph" {
    try std.testing.checkAllAllocationFailures(gpa, draw, .{});
}
