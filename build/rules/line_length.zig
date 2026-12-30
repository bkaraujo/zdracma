//! Build rule: fails when a line is longer than the limit, counted in characters.
//! Run by `build.of_file.zig`; its limit is `line_length` of `build.conf`.
const std = @import("std");

const group = @import("build/tools/group.zig");

/// A line past the limit: `number` counts from 1 and `length` is in characters.
pub const Line = struct { number: usize, length: usize };

pub const Context = u32;
pub const read = group.limit("line_length");

pub fn check(unit: *group.Unit, limit: u32) !usize {
    const found = try measure(unit.arena, unit.text, limit);
    for (found) |line| {
        std.debug.print("{s}/{s}:{d}: error: line has {d} characters (limit {d})\n", .{
            unit.root, unit.path, line.number, line.length, limit,
        });
    }
    return found.len;
}

/// The lines of `text` longer than `limit`. Bytes that are not UTF-8 count one each.
pub fn measure(arena: std.mem.Allocator, text: []const u8, limit: u32) ![]Line {
    var result: std.ArrayList(Line) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    var number: usize = 1;
    while (lines.next()) |line| : (number += 1) {
        const content = std.mem.trimEnd(u8, line, "\r");
        const length = std.unicode.utf8CountCodepoints(content) catch content.len;
        if (length > limit) try result.append(arena, .{ .number = number, .length = length });
    }
    return result.items;
}

test "counts characters, not bytes, without the line ending" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try measure(arena.allocator(), "abcd\r\nação\nabcde\n", 4);
    try std.testing.expectEqual(1, found.len);
    try std.testing.expectEqual(3, found[0].number);
    try std.testing.expectEqual(5, found[0].length);
}
