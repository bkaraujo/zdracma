//! The predictors of PNG, which the data of a Flate stream may have been written with.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("pdf/filter/types.zig");
const Neighbours = types.Neighbours;
const Shape = types.Shape;
const objects = @import("pdf/object/types.zig");
const Dict = objects.Dict;
const Error = objects.Error;

fn shapeOf(params: Dict) Error!Shape {
    const colors = @max(params.get("Colors").asIndex(), 1);
    const bits = if (params.get("BitsPerComponent") == .null) 8 else params.get("BitsPerComponent").asIndex();
    const columns = @max(params.get("Columns").asIndex(), 1);
    if (colors > 32 or bits > 16 or columns > 1 << 16) return error.Unreadable;
    return .{ .pixel = @max(colors * bits / 8, 1), .row = (colors * bits * columns + 7) / 8 };
}

/// Each row starts with the filter of PNG it was written with.
pub fn unpredict(a: Allocator, params: Dict, data: []const u8) Error![]const u8 {
    const shape = try shapeOf(params);
    var result: std.ArrayList(u8) = .empty;
    var at: usize = 0;
    while (at + shape.row + 1 <= data.len) : (at += shape.row + 1) {
        const start = result.items.len;
        try result.appendSlice(a, data[at + 1 ..][0..shape.row]);
        try unfilter(result.items, start, shape, data[at]);
    }
    return result.items;
}

/// Undoes the filter of the row that starts at `start`; those before it are already done.
fn unfilter(done: []u8, start: usize, shape: Shape, filter: u8) Error!void {
    for (start..done.len) |i| done[i] +%= try neighboursOf(done, start, shape, i).predicted(filter);
}

fn neighboursOf(done: []const u8, start: usize, shape: Shape, i: usize) Neighbours {
    const inside = i - start >= shape.pixel;
    const under = start >= shape.row;
    return .{
        .left = if (inside) done[i - shape.pixel] else 0,
        .up = if (under) done[i - shape.row] else 0,
        .corner = if (under and inside) done[i - shape.row - shape.pixel] else 0,
    };
}

pub fn predicted(self: Neighbours, filter: u8) Error!u8 {
    return switch (filter) {
        0 => 0,
        1 => self.left,
        2 => self.up,
        3 => @intCast((@as(u16, self.left) + self.up) / 2),
        4 => paeth(self),
        else => error.Unreadable,
    };
}

fn paeth(self: Neighbours) u8 {
    const estimate = @as(i16, self.left) + self.up - self.corner;
    const left = @abs(estimate - self.left);
    const up = @abs(estimate - self.up);
    const corner = @abs(estimate - self.corner);
    if (left <= up and left <= corner) return self.left;
    return if (up <= corner) self.up else self.corner;
}
