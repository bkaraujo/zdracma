const std = @import("std");

test "joins the cells of a line" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const cells = @import("pdf/cells.zig");
    const line: cells.Line = .{ .cells = &.{ .{ .left = 1, .text = "a" }, .{ .left = 9, .text = "b" } } };
    try std.testing.expectEqualStrings("a b", try line.text(arena.allocator()));
    try std.testing.expectEqualStrings("a", line.first().text);
    try std.testing.expectEqualStrings("b", line.last().text);
}
