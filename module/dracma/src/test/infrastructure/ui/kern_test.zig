const std = @import("std");
const equal = std.testing.expectEqual;

const kern = @import("infrastructure/ui/gfx/font/kern.zig");
const sfnt = @import("support/sfnt.zig");

/// A subtable of format 0 with `coverage` and the pairs (left, right, value).
fn subtable(out: *sfnt.Bytes, coverage: u16, pairs: []const [3]i16) void {
    out.ints(u16, &.{ 0, @intCast(14 + 6 * pairs.len), coverage, @intCast(pairs.len), 0, 0, 0 });
    for (pairs) |pair| out.ints(i16, &pair);
}

test "horizontal subtables of format 0 are summed; the others are left out" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var out: sfnt.Bytes = .{ .arena = arena.allocator() };
    out.ints(u16, &.{ 0, 3 });
    subtable(&out, 1, &.{ .{ 1, 2, -50 }, .{ 1, 3, 20 } });
    subtable(&out, 3, &.{.{ 1, 2, 999 }});
    subtable(&out, 1, &.{.{ 1, 2, -10 }});
    const table = (try kern.parse(out.list.items)).?;
    try equal(@as(i16, -60), table.value(1, 2));
    try equal(@as(i16, 20), table.value(1, 3));
    try equal(@as(i16, 0), table.value(2, 1));
}

test "no table, version 1 and a table cut short" {
    try equal(@as(?kern.Table, null), try kern.parse(null));
    try equal(@as(?kern.Table, null), try kern.parse(&.{ 0, 1, 0, 0, 0, 0, 0, 0 }));
    try std.testing.expectError(error.InvalidFont, kern.parse(&.{ 0, 0, 0, 1, 0, 0, 0, 20, 0, 1, 0, 5 }));
}
