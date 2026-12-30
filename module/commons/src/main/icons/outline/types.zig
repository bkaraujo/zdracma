//! The types of `icons/outline`, with their constants. The functions are in the other files of the directory; a type names
//! the ones that are its methods.
const std = @import("std");

const outlines = @import("icons/outline/outline.zig");
const parsers = @import("icons/outline/parser.zig");
const pens = @import("icons/outline/pen.zig");

/// The side of the square of an icon, in its units: the `viewBox` of the SVGs.
pub const units_per_em = 640;
/// The most a quadratic is from the cubic it stands for, in units.
pub const tolerance = 0.25;
/// The most quadratics a cubic is cut into.
pub const max_pieces = 64;

/// A point of a contour; off the curve, it is the control point of a quadratic.
pub const Point = struct { x: f32, y: f32, on: bool };

/// Contours of points, y up; `contour_ends` holds the index of the last point of each.
pub const Outline = struct {
    points: std.ArrayList(Point) = .empty,
    contour_ends: std.ArrayList(u32) = .empty,

    pub const deinit = outlines.deinit;
    pub const clear = outlines.clear;
};

/// `InvalidPath`: a command out of the subset, a number that can't be read, or a line or curve before any `M`.
pub const OutlineError = error{InvalidPath} || std.mem.Allocator.Error;

/// A point or a distance, x and then y, in units of the icon.
pub const Vec = @Vector(2, f32);

/// Reads the letters and numbers of the path data, from `index` on.
pub const Parser = struct {
    text: []const u8,
    index: usize = 0,

    pub const command = parsers.command;
    pub const point = parsers.point;
};

/// Draws the commands of the path data as points of `into`. `current` is the last point on the curve; `open`, whether
/// the contour has begun and not ended.
pub const Pen = struct {
    gpa: std.mem.Allocator,
    into: *Outline,
    current: Vec = .{ 0, 0 },
    open: bool = false,

    pub const move = pens.move;
    pub const line = pens.line;
    pub const cubic = pens.cubic;
    pub const close = pens.close;
};
