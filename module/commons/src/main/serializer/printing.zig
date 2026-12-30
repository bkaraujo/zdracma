//! The text buffer the printers of every format write to.

const std = @import("std");
const Allocator = std.mem.Allocator;

/// The text written so far, in memory of `a`. It has no `deinit`: whoever gives the allocator frees `text`.
pub const Output = struct {
    a: Allocator,
    text: std.ArrayList(u8) = .empty,

    pub fn add(self: *Output, piece: []const u8) Allocator.Error!void {
        try self.text.appendSlice(self.a, piece);
    }

    pub fn print(self: *Output, comptime format: []const u8, args: anytype) Allocator.Error!void {
        const piece = try std.fmt.allocPrint(self.a, format, args);
        defer self.a.free(piece);
        try self.add(piece);
    }

    /// A line break and `depth` times `indent`.
    pub fn line(self: *Output, depth: usize, indent: []const u8) Allocator.Error!void {
        try self.text.append(self.a, '\n');
        for (0..depth) |_| try self.add(indent);
    }
};
