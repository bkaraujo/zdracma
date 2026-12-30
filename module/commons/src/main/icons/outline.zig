//! The path data of an icon of `icons.zig` as the contours of a TrueType glyph: quadratics, y up, in a square of
//! `units_per_em`. Reads the subset of the SVG path data the icons use: absolute `M`, `L` and `C`, and `z`, the numbers
//! apart by spaces or commas, or by the sign of the next. Each cubic is cut into quadratics `tolerance` units from it at
//! most; each contour closes from its last point to its first.
const std = @import("std");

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

    pub fn deinit(self: *Outline, gpa: std.mem.Allocator) void {
        self.points.deinit(gpa);
        self.contour_ends.deinit(gpa);
    }

    pub fn clear(self: *Outline) void {
        self.points.clearRetainingCapacity();
        self.contour_ends.clearRetainingCapacity();
    }
};

/// `InvalidPath`: a command out of the subset, a number that can't be read, or a line or curve before any `M`.
pub const Error = error{InvalidPath} || std.mem.Allocator.Error;

/// The contours of the path data `path` into `into`, cleared first.
pub fn outline(gpa: std.mem.Allocator, path: []const u8, into: *Outline) Error!void {
    into.clear();
    var parser: Parser = .{ .text = path };
    var pen: Pen = .{ .gpa = gpa, .into = into };
    while (parser.command()) |letter| switch (letter) {
        'M' => try pen.move(try parser.point()),
        'L' => try pen.line(try parser.point()),
        'C' => try pen.cubic(.{ try parser.point(), try parser.point(), try parser.point() }),
        'z' => try pen.close(),
        else => return error.InvalidPath,
    };
    try pen.close();
}

/// A point or a distance, x and then y, in units of the icon.
const Vec = @Vector(2, f32);

/// Reads the letters and numbers of the path data, from `index` on.
const Parser = struct {
    text: []const u8,
    index: usize = 0,

    /// The next letter, or null at the end.
    fn command(self: *Parser) ?u8 {
        self.skipSeparators();
        if (self.index == self.text.len) return null;
        self.index += 1;
        return self.text[self.index - 1];
    }

    /// The next two numbers, y turned up.
    fn point(self: *Parser) Error!Vec {
        const x = try self.number();
        const y = try self.number();
        return .{ x, units_per_em - y };
    }

    fn number(self: *Parser) Error!f32 {
        self.skipSeparators();
        const start = self.index;
        if (self.index < self.text.len and self.text[self.index] == '-') self.index += 1;
        while (self.index < self.text.len and (std.ascii.isDigit(self.text[self.index]) or self.text[self.index] == '.')) {
            self.index += 1;
        }
        return std.fmt.parseFloat(f32, self.text[start..self.index]) catch error.InvalidPath;
    }

    fn skipSeparators(self: *Parser) void {
        while (self.index < self.text.len and (self.text[self.index] == ' ' or self.text[self.index] == ',')) self.index += 1;
    }
};

/// Draws the commands of the path data as points of `into`. `current` is the last point on the curve; `open`, whether
/// the contour has begun and not ended.
const Pen = struct {
    gpa: std.mem.Allocator,
    into: *Outline,
    current: Vec = .{ 0, 0 },
    open: bool = false,

    fn move(self: *Pen, to: Vec) Error!void {
        try self.close();
        self.open = true;
        try self.add(to, true);
    }

    fn line(self: *Pen, to: Vec) Error!void {
        if (!self.open) return error.InvalidPath;
        try self.add(to, true);
    }

    /// `controls`: the two controls and the end. Each of the `n` pieces of the cubic becomes the quadratic of control
    /// `(3 (c1 + c2) - (p0 + p3)) / 4`, which is `√3 / 36 · |p3 - 3 c2 + 3 c1 - p0|` from it at most; cut in `n`, that
    /// distance is divided by `n³`.
    fn cubic(self: *Pen, controls: [3]Vec) Error!void {
        if (!self.open) return error.InvalidPath;
        const curve: [4]Vec = .{ self.current, controls[0], controls[1], controls[2] };
        const third = curve[3] - splat(3) * curve[2] + splat(3) * curve[1] - curve[0];
        const distance = @sqrt(3.0) / 36.0 * @sqrt(@reduce(.Add, third * third));
        const pieces: u32 = @intFromFloat(@min(max_pieces, @max(1, @ceil(std.math.cbrt(distance / tolerance)))));
        const count: f32 = @floatFromInt(pieces);
        const third_step = splat(1 / (3 * count));
        for (0..pieces) |index| {
            // As fractions of `count`, so that the last ends at 1 exactly.
            const from = @as(f32, @floatFromInt(index)) / count;
            const to = @as(f32, @floatFromInt(index + 1)) / count;
            const p0 = at(curve, from);
            const p3 = at(curve, to);
            const c1 = p0 + third_step * slope(curve, from);
            const c2 = p3 - third_step * slope(curve, to);
            try self.add((splat(3) * (c1 + c2) - (p0 + p3)) / splat(4), false);
            try self.add(p3, true);
        }
    }

    fn close(self: *Pen) Error!void {
        if (!self.open) return;
        self.open = false;
        try self.into.contour_ends.append(self.gpa, @intCast(self.into.points.items.len - 1));
    }

    fn add(self: *Pen, to: Vec, on: bool) Error!void {
        try self.into.points.append(self.gpa, .{ .x = to[0], .y = to[1], .on = on });
        if (on) self.current = to;
    }
};

fn splat(value: f32) Vec {
    return @splat(value);
}

/// The point of the cubic at `t`.
fn at(curve: [4]Vec, t: f32) Vec {
    const u = 1 - t;
    return splat(u * u * u) * curve[0] + splat(3 * u * u * t) * curve[1] + splat(3 * u * t * t) * curve[2] + splat(t * t * t) * curve[3];
}

/// The derivative of the cubic at `t`.
fn slope(curve: [4]Vec, t: f32) Vec {
    const u = 1 - t;
    return splat(3 * u * u) * (curve[1] - curve[0]) + splat(6 * u * t) * (curve[2] - curve[1]) + splat(3 * t * t) * (curve[3] - curve[2]);
}
