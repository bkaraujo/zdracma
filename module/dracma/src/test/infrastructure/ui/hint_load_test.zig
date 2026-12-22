const std = @import("std");
const equal = std.testing.expectEqual;
const gpa = std.testing.allocator;

const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const outlines = @import("infrastructure/ui/gfx/font/outline.zig");
const Point = outlines.Point;
const sfnt = @import("support/sfnt.zig");

/// SVTCA[y], MDAP[rnd] 0: the first point's height to the pixel.
const round_first = [_]u8{ 0x00, 0xB0, 0, 0x2F };
/// CALL of a function that is not there.
const failing = [_]u8{ 0xB0, 99, 0x2B };
/// 10 pixels in 26.6; at 1000 units per em, 100 units are 64.
const size = 640;

/// The two points of a line, (100, 50) to (300, 50).
fn line(a: std.mem.Allocator, code: []const u8) []const u8 {
    return sfnt.instructed(a, &.{&.{ .{ .x = 100, .y = 50 }, .{ .x = 300, .y = 50 } }}, code);
}

/// Glyph `glyph` of `font` hinted at 10 pixels into `out`; null for a font the hinter does not take.
fn hinted(a: std.mem.Allocator, font: sfnt.Font, glyph: u16, out: *outlines.Outline) !?bool {
    const parsed = try a.create(fonts.Font);
    parsed.* = try .parse(font.build(a));

    const hinters = @import("infrastructure/ui/gfx/font/hint/hinter.zig");
    var hinter = try hinters.Hinter.init(gpa, parsed) orelse return null;
    defer hinter.deinit(gpa);
    return try hinter.outline(gpa, glyph, size, out);
}

fn point(x: f32, y: f32) Point {
    return .{ .x = x, .y = y, .on = true };
}

test "a simple glyph runs its instructions; without them it is only scaled" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var out: outlines.Outline = .{};
    defer out.deinit(gpa);
    const font: sfnt.Font = .{ .glyphs = &.{ &.{}, line(a, &round_first), line(a, &.{}) }, .hinting = .{} };
    try equal(true, (try hinted(a, font, 1, &out)).?);
    try std.testing.expectEqualSlices(Point, &.{ point(1, 1), point(3, 0.5) }, out.points.items);
    try std.testing.expectEqualSlices(u32, &.{1}, out.contour_ends.items);
    try equal(true, (try hinted(a, font, 2, &out)).?);
    try std.testing.expectEqualSlices(Point, &.{ point(1, 0.5), point(3, 0.5) }, out.points.items);
    try equal(true, (try hinted(a, font, 0, &out)).?);
    try equal(0, out.points.items.len);
}

test "a composite glyph: each component hinted, scaled and moved, then its own instructions on all" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var out: outlines.Outline = .{};
    defer out.deinit(gpa);
    const glyph = sfnt.compositeWith(a, &.{
        // Moved by 10 units (6.4 in 26.6, to 6), not rounded; at half size; moved 100 up, rounded, hinted itself.
        .{ .glyph = 2, .flags = 2 | 0x20, .rest = &.{ 10, 10 } },
        .{ .glyph = 2, .flags = 2 | 8 | 0x20, .rest = &.{ 0, 0, 0x20, 0 } },
        .{ .glyph = 1, .flags = 2 | 4 | 0x100, .rest = &.{ 0, 100 } },
    }, &round_first);
    const plain = sfnt.composite(a, &.{.{ .glyph = 2, .flags = 2, .rest = &.{ 0, 0 } }});
    const font: sfnt.Font = .{ .glyphs = &.{ &.{}, line(a, &round_first), line(a, &.{}), glyph, plain }, .hinting = .{} };
    try equal(true, (try hinted(a, font, 3, &out)).?);
    const expected = [_]Point{ point(70.0 / 64.0, 1), point(198.0 / 64.0, 38.0 / 64.0), point(0.5, 0.25), point(1.5, 0.25), point(1, 2), point(3, 1.5) };
    try std.testing.expectEqualSlices(Point, &expected, out.points.items);
    try std.testing.expectEqualSlices(u32, &.{ 1, 3, 5 }, out.contour_ends.items);
    try equal(true, (try hinted(a, font, 4, &out)).?);
    try std.testing.expectEqualSlices(Point, &.{ point(1, 0.5), point(3, 0.5) }, out.points.items);
}

/// 256 points on one contour.
fn many(a: std.mem.Allocator) []const u8 {
    const points = a.alloc(sfnt.P, 256) catch @panic("out of memory");
    for (points, 0..) |*p, n| p.* = .{ .x = @intCast(n), .y = 0 };
    return sfnt.simple(a, &.{points});
}

/// 16 times `glyph`.
fn sixteen(a: std.mem.Allocator, glyph: u16) []const u8 {
    var components: [16]sfnt.Component = @splat(.{ .glyph = glyph, .flags = 2 | 0x20, .rest = &.{ 0, 0 } });
    components[15].flags = 2;
    return sfnt.composite(a, &components);
}

test "a glyph the hinter cannot load is not hinted: matched points, a scaled offset, a cycle, too many points" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var out: outlines.Outline = .{};
    defer out.deinit(gpa);
    const glyphs = [_][]const u8{
        &.{},
        line(a, &.{}),
        sfnt.composite(a, &.{.{ .glyph = 1, .flags = 0, .rest = &.{ 0, 0 } }}),
        sfnt.composite(a, &.{.{ .glyph = 1, .flags = 2 | 8 | 0x800, .rest = &.{ 1, 1, 0x40, 0 } }}),
        sfnt.composite(a, &.{.{ .glyph = 4, .flags = 2, .rest = &.{ 0, 0 } }}),
        many(a),
        sixteen(a, 5),
        sixteen(a, 6),
    };
    const font: sfnt.Font = .{ .glyphs = &glyphs, .hinting = .{} };
    for ([_]u16{ 2, 3, 4, 7 }) |glyph| try equal(false, (try hinted(a, font, glyph, &out)).?);
    try equal(true, (try hinted(a, font, 6, &out)).?);
    try equal(4096, out.points.items.len);
}

test "the font program, the program of the size, and what they leave" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var out: outlines.Outline = .{};
    defer out.deinit(gpa);
    const glyphs = [_][]const u8{ &.{}, line(a, &round_first) };
    try equal(null, try hinted(a, .{ .glyphs = &glyphs }, 1, &out));
    try equal(null, try hinted(a, .{ .glyphs = &glyphs, .hinting = .{ .fpgm = &failing } }, 1, &out));
    try equal(false, (try hinted(a, .{ .glyphs = &glyphs, .hinting = .{ .prep = &failing } }, 1, &out)).?);
    // Storage 0 is 0 on the first run of the size, 1 on the second, which then fails.
    const second = [_]u8{ 0xB0, 0, 0x43, 0x58, 0xB0, 99, 0x2B, 0x1B, 0xB1, 0, 1, 0x42, 0x59 };
    try equal(false, (try hinted(a, .{ .glyphs = &glyphs, .hinting = .{ .prep = &second } }, 1, &out)).?);
    // INSTCTRL 1: no hinting.
    try equal(false, (try hinted(a, .{ .glyphs = &glyphs, .hinting = .{ .prep = &.{ 0xB1, 1, 1, 0x8E } } }, 1, &out)).?);
    // A control value of 100 units, 64 at this size, to move the point to; phantom points from OS/2.
    const to_cvt = [_]u8{ 0x00, 0xB1, 0, 0, 0x3E };
    const moved = [_][]const u8{ &.{}, line(a, &to_cvt) };
    const font: sfnt.Font = .{ .glyphs = &moved, .hinting = .{ .cvt = &.{100}, .os2 = .{ 800, -200 } } };
    try equal(true, (try hinted(a, font, 1, &out)).?);
    try std.testing.expectEqualSlices(Point, &.{ point(1, 1), point(3, 0.5) }, out.points.items);
}

test "the glyph cache: a size of 0 gives nothing; a font with nothing to hint is drawn as scaled" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const list = [_]fonts.Font{try .parse((sfnt.Font{ .glyphs = &.{ &.{}, line(a, &round_first) } }).build(a))};

    const cache = @import("infrastructure/ui/gfx/glyphs.zig");
    var glyphs: cache.Glyphs = try .init(gpa, &list, 64, 64);
    defer glyphs.deinit();
    glyphs.beginFrame();

    const commands = @import("infrastructure/ui/gfx/commands.zig");
    const key: commands.GlyphKey = .{ .font = @enumFromInt(0), .glyph = 1, .size = 0, .scale = 120, .subpixel = 0 };
    try equal(null, glyphs.coverage(key));
    var sized = key;
    sized.size = size;
    try equal(1, glyphs.coverage(sized).?.height);
}
