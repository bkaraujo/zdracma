//! A page of a document in lines of cells: what a table shows, each value with where it stands, in points.
const std = @import("std");
const Allocator = std.mem.Allocator;

/// A value and where it starts and ends across the page, in whole points from its left edge.
pub const Cell = struct { left: i32, right: i32 = 0, text: []const u8 };

/// The cells at the same height of a page.
pub const Line = struct {
    /// From left to right; never empty.
    cells: []const Cell,

    pub fn first(self: Line) Cell {
        return self.cells[0];
    }

    pub fn last(self: Line) Cell {
        return self.cells[self.cells.len - 1];
    }

    /// The cells apart by a space.
    pub fn text(self: Line, a: Allocator) Allocator.Error![]const u8 {
        var result: std.ArrayList(u8) = .empty;
        for (self.cells, 0..) |cell, i| {
            if (i > 0) try result.append(a, ' ');
            try result.appendSlice(a, cell.text);
        }
        return result.items;
    }
};
