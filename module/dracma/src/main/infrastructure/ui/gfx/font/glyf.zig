//! The `loca` and `glyf` tables: where each glyph is and its contours, simple or made of other glyphs.
const std = @import("std");
const Allocator = std.mem.Allocator;

const bytes = @import("infrastructure/ui/gfx/font/bytes.zig");
const outlines = @import("infrastructure/ui/gfx/font/outline.zig");
const Outline = outlines.Outline;

/// What reading an outline fails with.
pub const Error = bytes.Error || Allocator.Error;

/// How deep a composite glyph may nest; deeper, as in a cycle, the font is invalid.
pub const max_depth = 8;
/// Points of a glyph, its components included.
pub const max_points = 0xFFFF;

/// The two tables, inside the font's bytes: `long` tells offsets of 32 bits in `loca`, `count` is how many glyphs.
pub const Tables = struct {
    glyf: []const u8,
    loca: []const u8,
    long: bool,
    count: u16,

    pub fn init(loca: []const u8, glyf: []const u8, count: u16, long: bool) bytes.Error!Tables {
        const size: u64 = if (long) 4 else 2;
        return .{ .glyf = glyf, .loca = try bytes.slice(loca, 0, (@as(u64, count) + 1) * size), .long = long, .count = count };
    }

    /// The bytes of `glyph`; none for a glyph with no outline.
    pub fn data(self: Tables, glyph: u16) bytes.Error![]const u8 {
        if (glyph >= self.count) return error.InvalidFont;
        const start = try self.offset(glyph);
        const end = try self.offset(@as(u32, glyph) + 1);
        if (end < start) return error.InvalidFont;
        return bytes.slice(self.glyf, start, end - start);
    }

    fn offset(self: Tables, glyph: u32) bytes.Error!u64 {
        if (self.long) return try bytes.int(u32, self.loca, 4 * @as(u64, glyph));
        return @as(u64, try bytes.int(u16, self.loca, 2 * @as(u64, glyph))) * 2;
    }
};

/// Appends the contours of `glyph` to `out`.
pub fn load(gpa: Allocator, tables: Tables, glyph: u16, out: *Outline, depth: u8) Error!void {
    if (depth > max_depth) return error.InvalidFont;
    const data = try tables.data(glyph);
    if (data.len == 0) return;
    const contours = try bytes.int(i16, data, 0);
    if (contours >= 0) return simple(gpa, data, @intCast(contours), out);
    return composite(gpa, tables, data, out, depth);
}

/// The instructions of a simple glyph with `contours` contours.
pub fn instructions(data: []const u8, contours: u16) bytes.Error![]const u8 {
    const at = 10 + 2 * @as(u64, contours);
    return bytes.slice(data, at + 2, try bytes.int(u16, data, at));
}

/// Appends a simple glyph: the ends of its contours, the instructions (skipped), the flags and the coordinates, x then
/// y, as deltas.
pub fn simple(gpa: Allocator, data: []const u8, contours: u16, out: *Outline) Error!void {
    const first: u32 = @intCast(out.points.items.len);
    var count: u32 = 0;
    for (0..contours) |n| {
        const end = try bytes.int(u16, data, 10 + 2 * @as(u64, n));
        if (end < count) return error.InvalidFont;
        count = @as(u32, end) + 1;
        try out.contour_ends.append(gpa, first + end);
    }
    if (first + count > max_points) return error.InvalidFont;
    const code = try bytes.int(u16, data, 10 + 2 * @as(u64, contours));
    try out.flags.resize(gpa, count);
    try out.points.resize(gpa, first + count);
    const points = out.points.items[first..];
    var at = try readFlags(data, 12 + 2 * @as(u64, contours) + code, out.flags.items);
    at = try coordinates(data, at, out.flags.items, points, .x);
    _ = try coordinates(data, at, out.flags.items, points, .y);
}

/// Flag of a point of a simple glyph: it is on the curve, not a control point.
const on_curve = 1;
/// Flag of a point of a simple glyph: the next byte says how many more points have the same flags.
const repeat = 8;

fn readFlags(data: []const u8, start: u64, flags: []u8) bytes.Error!u64 {
    var at = start;
    var n: usize = 0;
    while (n < flags.len) {
        const flag = try bytes.int(u8, data, at);
        at += 1;
        var times: usize = 1;
        if (flag & repeat != 0) {
            times += try bytes.int(u8, data, at);
            at += 1;
        }
        if (n + times > flags.len) return error.InvalidFont;
        @memset(flags[n..][0..times], flag);
        n += times;
    }
    return at;
}

/// Which coordinate `coordinates` reads; the names are the fields of `Point`.
const Axis = enum { x, y };

fn coordinates(data: []const u8, start: u64, flags: []const u8, points: []outlines.Point, comptime axis: Axis) bytes.Error!u64 {
    var at = start;
    var value: i32 = 0;
    for (flags, points) |flag, *point| {
        value += try delta(data, &at, flag, axis);
        @field(point, @tagName(axis)) = @floatFromInt(value);
        point.on = flag & on_curve != 0;
    }
    return at;
}

/// A byte when short, its sign in the "same" bit; otherwise, with "same", 0 (it repeats the previous coordinate).
fn delta(data: []const u8, at: *u64, flag: u8, comptime axis: Axis) bytes.Error!i32 {
    const short: u8 = if (axis == .x) 2 else 4;
    const same: u8 = if (axis == .x) 16 else 32;
    const start = at.*;
    if (flag & short != 0) {
        at.* += 1;
        const value: i32 = try bytes.int(u8, data, start);
        return if (flag & same != 0) value else -value;
    }
    if (flag & same != 0) return 0;
    at.* += 2;
    return try bytes.int(i16, data, start);
}

/// Flag of a component: its two arguments are of 16 bits, not of 8.
pub const words = 1;
/// Flag of a component: its arguments are an offset, not two points to match.
pub const xy_values = 2;
/// Flag of a component: its offset, once scaled, is rounded to the grid; the hinting does it only in y.
pub const round_xy = 4;
/// Flag of a component: one scale follows, for both axes.
pub const one_scale = 8;
/// Flag of a component: another one follows it.
pub const more = 0x20;
/// Flag of a component: two scales follow, of x and of y.
pub const two_scales = 0x40;
/// Flag of a component: the four values of its matrix follow.
pub const matrix = 0x80;
/// Flag of a component: instructions follow the last one.
pub const with_instructions = 0x100;
/// Flag of a component: its matrix scales its offset too, which the hinting does not support.
pub const scaled_offset = 0x800;

/// A component of a composite glyph: another glyph, its flags, its offset (or, without `xy_values`, the points to
/// match) and its matrix `a b c d` in 2.14 (x' = a·x + c·y, y' = b·x + d·y).
pub const Component = struct { glyph: u16, flags: u16, arguments: [2]i16, matrix: [4]i16 };

/// The components of a composite glyph, then its instructions.
pub const Components = struct {
    data: []const u8,
    at: u64 = 10,
    flags: u16 = more,

    pub fn next(self: *Components) bytes.Error!?Component {
        if (self.flags & more == 0) return null;
        const flags = try bytes.int(u16, self.data, self.at);
        const glyph = try bytes.int(u16, self.data, self.at + 2);
        self.at += 4;
        self.flags = flags;
        const offset = try arguments(self.data, &self.at, flags);
        return .{ .glyph = glyph, .flags = flags, .arguments = offset, .matrix = try scales(self.data, &self.at, flags) };
    }

    /// After the last component: the instructions, when its flags have `with_instructions`.
    pub fn instructions(self: *const Components) bytes.Error![]const u8 {
        if (self.flags & with_instructions == 0) return &.{};
        return bytes.slice(self.data, self.at + 2, try bytes.int(u16, self.data, self.at));
    }
};

/// Components, each another glyph moved and transformed; their points must be placed by offset, not by matching.
fn composite(gpa: Allocator, tables: Tables, data: []const u8, out: *Outline, depth: u8) Error!void {
    var components: Components = .{ .data = data };
    while (try components.next()) |component| {
        if (component.flags & xy_values == 0) return error.UnsupportedFont;
        const offset = [2]f32{ @floatFromInt(component.arguments[0]), @floatFromInt(component.arguments[1]) };
        var transform: [4]f32 = undefined;
        for (&transform, component.matrix) |*value, raw| value.* = @as(f32, @floatFromInt(raw)) / 16384;
        const first = out.points.items.len;
        try load(gpa, tables, component.glyph, out, depth + 1);
        for (out.points.items[first..]) |*point| {
            const x = point.x;
            point.x = transform[0] * x + transform[2] * point.y + offset[0];
            point.y = transform[1] * x + transform[3] * point.y + offset[1];
        }
    }
}

fn arguments(data: []const u8, at: *u64, flags: u16) bytes.Error![2]i16 {
    const start = at.*;
    if (flags & words != 0) {
        at.* += 4;
        return .{ try bytes.int(i16, data, start), try bytes.int(i16, data, start + 2) };
    }
    at.* += 2;
    return .{ try bytes.int(i8, data, start), try bytes.int(i8, data, start + 1) };
}

/// The matrix, from one scale, one per axis, or all four.
fn scales(data: []const u8, at: *u64, flags: u16) bytes.Error![4]i16 {
    if (flags & one_scale != 0) {
        const scale = try fixed(data, at);
        return .{ scale, 0, 0, scale };
    }
    if (flags & two_scales != 0) {
        const x = try fixed(data, at);
        return .{ x, 0, 0, try fixed(data, at) };
    }
    if (flags & matrix == 0) return .{ 0x4000, 0, 0, 0x4000 };
    var result: [4]i16 = undefined;
    for (&result) |*value| value.* = try fixed(data, at);
    return result;
}

/// A 2.14 number at `at`, which moves past it.
fn fixed(data: []const u8, at: *u64) bytes.Error!i16 {
    const value = try bytes.int(i16, data, at.*);
    at.* += 2;
    return value;
}
