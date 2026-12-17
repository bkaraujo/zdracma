const std = @import("std");
const equal = std.testing.expectEqual;

const cmap = @import("infrastructure/ui/gfx/font/cmap.zig");
const sfnt = @import("support/sfnt.zig");

test "the best subtable wins, whatever the order" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const four = sfnt.format4(a, &.{.{ .start = 0xFFFF, .end = 0xFFFF, .delta = 1 }});
    const twelve = sfnt.format12(a, &.{.{ .start = 'a', .end = 'z', .glyph = 10 }});
    const best = try cmap.choose(sfnt.cmap(a, &.{
        .{ .platform = 0, .encoding = 3, .subtable = four },
        .{ .platform = 1, .encoding = 0, .subtable = four },
        .{ .platform = 3, .encoding = 10, .subtable = twelve },
        .{ .platform = 0, .encoding = 4, .subtable = twelve },
        .{ .platform = 3, .encoding = 1, .subtable = four },
    }));
    try equal(cmap.Format.twelve, best.format);
    try equal(@as(u16, 12), try cmap.lookup(best, 'c'));
    const unicode = try cmap.choose(sfnt.cmap(a, &.{
        .{ .platform = 0, .encoding = 3, .subtable = four },
        .{ .platform = 0, .encoding = 4, .subtable = twelve },
    }));
    try equal(cmap.Format.twelve, unicode.format);
    try std.testing.expectError(error.UnsupportedFont, cmap.choose(sfnt.cmap(a, &.{
        .{ .platform = 1, .encoding = 0, .subtable = four },
        .{ .platform = 3, .encoding = 10, .subtable = four },
    })));
}

test "format 12: in a group, between groups and past the last" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const subtable: cmap.Subtable = .{ .format = .twelve, .data = sfnt.format12(a, &.{
        .{ .start = 'A', .end = 'C', .glyph = 1 },
        .{ .start = 0x1F600, .end = 0x1F601, .glyph = 4 },
        .{ .start = 0x1F700, .end = 0x1F700, .glyph = 0xFFFFFFF0 },
    }) };
    const cases = [_]struct { u21, u16 }{ .{ 'A', 1 }, .{ 'C', 3 }, .{ 'D', 0 }, .{ 0x1F601, 5 }, .{ 0x1F700, 0xFFFF }, .{ 0x10FFFF, 0 } };
    for (cases) |case| try equal(case[1], try cmap.lookup(subtable, case[0]));
}

test "format 4: deltas, the glyph array and no final segment" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const subtable: cmap.Subtable = .{ .format = .four, .data = sfnt.format4(a, &.{
        .{ .start = 'A', .end = 'B', .delta = 1 -% @as(u16, 'A') },
        .{ .start = 'a', .end = 'c', .delta = 2, .glyphs = &.{ 7, 0, 9 } },
    }) };
    const cases = [_]struct { u21, u16 }{ .{ 'A', 1 }, .{ 'B', 2 }, .{ 'C', 0 }, .{ 'a', 9 }, .{ 'b', 0 }, .{ 'c', 11 }, .{ 'z', 0 } };
    for (cases) |case| try equal(case[1], try cmap.lookup(subtable, case[0]));
}
