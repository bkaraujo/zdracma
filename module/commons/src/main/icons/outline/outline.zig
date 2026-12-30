//! The path data of an icon as the contours of a TrueType glyph: quadratics, y up, in a square of `units_per_em`. Reads the
//! subset of the SVG path data the icons use: absolute `M`, `L` and `C`, and `z`, the numbers apart by spaces or commas,
//! or by the sign of the next. Each cubic is cut into quadratics `tolerance` units from it at most; each contour closes
//! from its last point to its first.
const std = @import("std");

const types = @import("icons/outline/types.zig");

/// The contours of the path data `path` into `into`, cleared first.
pub fn outline(gpa: std.mem.Allocator, path: []const u8, into: *types.Outline) types.OutlineError!void {
    into.clear();
    var parser: types.Parser = .{ .text = path };
    var pen: types.Pen = .{ .gpa = gpa, .into = into };
    while (parser.command()) |letter| switch (letter) {
        'M' => try pen.move(try parser.point()),
        'L' => try pen.line(try parser.point()),
        'C' => try pen.cubic(.{ try parser.point(), try parser.point(), try parser.point() }),
        'z' => try pen.close(),
        else => return error.InvalidPath,
    };
    try pen.close();
}

pub fn deinit(self: *types.Outline, gpa: std.mem.Allocator) void {
    self.points.deinit(gpa);
    self.contour_ends.deinit(gpa);
}

pub fn clear(self: *types.Outline) void {
    self.points.clearRetainingCapacity();
    self.contour_ends.clearRetainingCapacity();
}
