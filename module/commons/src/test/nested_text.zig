//! Text with one thing inside the other many times, for the readers that limit their depth.
const std = @import("std");
const Allocator = std.mem.Allocator;

/// `open`, `times` times, then `middle`, then `close` as many times.
pub fn nested(a: Allocator, times: usize, open: []const u8, middle: []const u8, close: []const u8) Allocator.Error![]const u8 {
    var text: std.ArrayList(u8) = .empty;
    for (0..times) |_| try text.appendSlice(a, open);
    try text.appendSlice(a, middle);
    for (0..times) |_| try text.appendSlice(a, close);
    return text.items;
}
