const std = @import("std");
const equal = std.testing.expectEqual;
const gpa = std.testing.allocator;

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

// The heights the hinting rounds up were cut at the top (body text at 16).
test "a hinted glyph is inside the bounds its text gives it, at every size of the settings" {
    const layouts = @import("infrastructure/ui/gfx/text/layout.zig");
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const list = [_]fonts.Font{ try .parse(embedded.regular), try .parse(embedded.bold) };
    var glyphs: cache.Glyphs = try .init(gpa, &list, 1024, 1024);
    defer glyphs.deinit();
    const text = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789ÁÂÃÇÉÊÍÓÔÕÚáâãçéêíóôõú$%()+-−.,:/›·…";
    for (&list, 0..) |*font, face| {
        for ([_]u16{ 12, 14, 18, 24, 36 }) |points| {
            for (0..30) |n| {
                // The body from 10 to 24, on a screen of scale 1 and on one of 2.
                const screen: usize = if (n < 15) 120 else 240;
                const body = 10 + n % 15;
                glyphs.beginFrame();
                const scale: u16 = @intCast((screen * body + 7) / 14);
                const style: layouts.Style = .{ .font = @enumFromInt(face), .size = points * 64, .scale = scale };
                const laid = try layouts.layout(arena.allocator(), font, style, text, .{});
                for (laid.glyphs) |placed| {
                    const found = glyphs.coverage(.{
                        .font = style.font,
                        .glyph = placed.glyph,
                        .size = style.size,
                        .scale = scale,
                        .subpixel = placed.subpixel,
                    }).?;
                    const drawn: commands.Rect = .{ .x = placed.x + found.left, .y = placed.y + found.top, .w = found.width, .h = found.height };
                    if (!placed.bounds.contains(drawn)) std.debug.print("face {d}, {d} pt, body {d}, glyph {d}: {any} out of {any}\n", .{ face, points, body, placed.glyph, drawn, placed.bounds });
                    try std.testing.expect(placed.bounds.contains(drawn));
                }
            }
        }
    }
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
