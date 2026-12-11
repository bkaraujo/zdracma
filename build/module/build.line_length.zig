//! Build module: fails when a line is longer than the limit, counted in characters.
//! `build.zig` finds it and runs it as `line_length <build.conf> <directory>...`; its limit is `line_length` of that file.
const std = @import("std");
const source = @import("build/tools/source.zig");

pub const Line = struct { number: usize, length: usize };

pub fn main(init: std.process.Init) !void {
    try source.run(init, "line_length", report);
}

fn report(arena: std.mem.Allocator, file: source.File, limit: u32) !usize {
    const found = try measure(arena, file.text, limit);
    for (found) |line| {
        std.debug.print("{s}/{s}:{d}: error: line has {d} characters (limit {d})\n", .{
            file.root, file.path, line.number, line.length, limit,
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
