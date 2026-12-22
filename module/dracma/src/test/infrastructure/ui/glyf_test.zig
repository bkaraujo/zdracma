const std = @import("std");
const equal = std.testing.expectEqual;
const gpa = std.testing.allocator;

const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const outlines = @import("infrastructure/ui/gfx/font/outline.zig");
const Point = outlines.Point;
const sfnt = @import("support/sfnt.zig");

fn point(x: f32, y: f32, on: bool) Point {
    return .{ .x = x, .y = y, .on = on };
}

/// The outline of glyph `glyph` of a made-up font with these glyphs.
fn outlineOf(arena: std.mem.Allocator, made: sfnt.Font, glyph: u16, out: *outlines.Outline) !void {
    const font: fonts.Font = try .parse(made.build(arena));
    try font.outline(gpa, glyph, out);
}

test "Liberation Sans: simple and composite glyphs" {
    const embedded = @import("infrastructure/ui/gfx/font/embedded.zig");
    const font: fonts.Font = try .parse(embedded.regular);
    var outline: outlines.Outline = .{};
    defer outline.deinit(gpa);
    try font.outline(gpa, font.glyphIndex('A'), &outline);
    try equal(@as(usize, 2), outline.contour_ends.items.len);
    try font.outline(gpa, font.glyphIndex(0xE7), &outline);
    try std.testing.expect(outline.contour_ends.items.len >= 2);
    try font.outline(gpa, font.glyphIndex(' '), &outline);
    try equal(@as(usize, 0), outline.points.items.len);
    try font.outline(gpa, font.glyphIndex(0xA0), &outline);
    try equal(@as(usize, 0), outline.points.items.len);
}

test "short and repeated coordinates and flags" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var outline: outlines.Outline = .{};
    defer outline.deinit(gpa);
    const glyph = [_]u8{
        0, 1, 0, 0, 0, 0, 0, 0, 0, 0, // one contour, no box
        0, 3, // its last point
        0, 2, 0xAA, 0xBB, // instructions, skipped
        0x37, 0x15, 0x2B, 1, // flags; the last one twice
        10, 5, 5, // x: +10, same, -5, -5
        20, 7, // y: +20, -7, same, same
    };
    try outlineOf(arena.allocator(), .{ .glyphs = &.{ &.{}, &glyph } }, 1, &outline);
    try std.testing.expectEqualSlices(Point, &.{ point(10, 20, true), point(10, 13, true), point(5, 13, true), point(0, 13, true) }, outline.points.items);
    try std.testing.expectEqualSlices(u32, &.{3}, outline.contour_ends.items);
}

test "malformed simple glyphs" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var outline: outlines.Outline = .{};
    defer outline.deinit(gpa);
    const header: [8]u8 = @splat(0);
    const decreasing = [_]u8{ 0, 2 } ++ header ++ .{ 0, 3, 0, 1, 0, 0 };
    const too_many = [_]u8{ 0, 1 } ++ header ++ .{ 0xFF, 0xFF, 0, 0 };
    const repeated_past = [_]u8{ 0, 1 } ++ header ++ .{ 0, 1, 0, 0, 0x09, 5 };
    for ([_][]const u8{ &decreasing, &too_many, &repeated_past }) |glyph| {
        const result = outlineOf(arena.allocator(), .{ .glyphs = &.{ &.{}, glyph } }, 1, &outline);
        try std.testing.expectError(error.InvalidFont, result);
    }
}

test "composite glyphs: arguments, scales, depth" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var outline: outlines.Outline = .{};
    defer outline.deinit(gpa);
    const dot = sfnt.simple(a, &.{&.{.{ .x = 100, .y = 50 }}});
    const glyph = sfnt.composite(a, &.{
        .{ .glyph = 1, .flags = 1 | 2 | 8 | 0x20, .rest = &.{ 0, 10, 0xFF, 0xF6, 0x20, 0 } },
        .{ .glyph = 1, .flags = 2 | 0x40 | 0x20, .rest = &.{ 5, 0xFB, 0x40, 0, 0xC0, 0 } },
        .{ .glyph = 1, .flags = 2 | 0x80 | 0x20, .rest = &.{ 0, 0, 0, 0, 0x40, 0, 0x40, 0, 0, 0 } },
        .{ .glyph = 1, .flags = 2, .rest = &.{ 1, 2 } },
    });
    try outlineOf(a, .{ .glyphs = &.{ &.{}, dot, glyph }, .loca_format = 1 }, 2, &outline);
    const expected = [_]Point{ point(60, 15, true), point(105, -55, true), point(50, 100, true), point(101, 52, true) };
    try std.testing.expectEqualSlices(Point, &expected, outline.points.items);
    try std.testing.expectEqualSlices(u32, &.{ 0, 1, 2, 3 }, outline.contour_ends.items);
    const matching = sfnt.composite(a, &.{.{ .glyph = 1, .flags = 0, .rest = &.{ 0, 0 } }});
    try std.testing.expectError(error.UnsupportedFont, outlineOf(a, .{ .glyphs = &.{ &.{}, dot, matching } }, 2, &outline));
    const cycle = sfnt.composite(a, &.{.{ .glyph = 1, .flags = 2, .rest = &.{ 0, 0 } }});
    try std.testing.expectError(error.InvalidFont, outlineOf(a, .{ .glyphs = &.{ &.{}, cycle } }, 1, &outline));
}

test "loca: offsets going back, a glyph past the last" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var outline: outlines.Outline = .{};
    defer outline.deinit(gpa);
    const font: fonts.Font = try .parse((sfnt.Font{ .glyphs = &.{ &.{}, &.{} }, .loca = &.{ 0, 4, 0, 2, 0, 2 } }).build(a));
    try std.testing.expectError(error.InvalidFont, font.outline(gpa, 0, &outline));
    try std.testing.expectError(error.InvalidFont, font.outline(gpa, 2, &outline));
}
