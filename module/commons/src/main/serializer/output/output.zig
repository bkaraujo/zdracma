//! The functions of `Output`, the text buffer the printers of every format write to.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("serializer/output/types.zig");

pub fn add(self: *types.Output, piece: []const u8) Allocator.Error!void {
    try self.text.appendSlice(self.a, piece);
}

pub fn print(self: *types.Output, comptime format: []const u8, args: anytype) Allocator.Error!void {
    const piece = try std.fmt.allocPrint(self.a, format, args);
    defer self.a.free(piece);
    try self.add(piece);
}

/// A line break and `depth` times `indent`.
pub fn line(self: *types.Output, depth: usize, indent: []const u8) Allocator.Error!void {
    try self.text.append(self.a, '\n');
    for (0..depth) |_| try self.add(indent);
}
