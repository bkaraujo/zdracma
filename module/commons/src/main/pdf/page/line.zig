//! Reading a line of cells.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("pdf/page/types.zig");
const Cell = types.Cell;
const Line = types.Line;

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
