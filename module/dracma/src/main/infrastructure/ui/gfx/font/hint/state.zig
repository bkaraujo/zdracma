//! The graphics state of the interpreter and the zones of points it moves.
const std = @import("std");

const rounding = @import("infrastructure/ui/gfx/font/hint/round.zig");

/// A unit vector in 2.14: `0x4000, 0` is the x axis.
pub const Vector = [2]i32;

/// The two axes, as vectors.
pub const x_axis: Vector = .{ 0x4000, 0 };
pub const y_axis: Vector = .{ 0, 0x4000 };

/// What the instructions set for the ones after them, with TrueType's defaults; distances and cut-ins in 26.6.
pub const GraphicsState = struct {
    /// The reference points `rp0`, `rp1` and `rp2`.
    rp: [3]u16 = .{ 0, 0, 0 },
    /// The zone of `zp0`, `zp1` and `zp2`: 0 the twilight, 1 the glyph.
    gep: [3]u1 = .{ 1, 1, 1 },
    projection: Vector = x_axis,
    freedom: Vector = x_axis,
    /// The projection vector of the original points.
    dual: Vector = x_axis,
    loop: i32 = 1,
    minimum_distance: i32 = 64,
    round: rounding.Mode = .grid,
    super: rounding.Super = .{},
    auto_flip: bool = true,
    control_value_cutin: i32 = 68,
    single_width_cutin: i32 = 0,
    single_width: i32 = 0,
    delta_base: i32 = 9,
    delta_shift: i32 = 3,
    /// Bit 1: no hinting; bit 2: glyphs start from the default graphics state (not kept); bit 4: hinting may move x
    /// (no backward compatibility).
    instruct_control: u8 = 0,
    scan_control: bool = false,
    scan_type: i32 = 0,
};

/// Bits of the flags of a point: it is on the curve; an instruction moved it in x; one moved it in y.
pub const on_curve: u8 = 1;
pub const touched_x: u8 = 8;
pub const touched_y: u8 = 16;

/// Points in 26.6: where they are (`cur`), where they were before the program (`org`) and, unscaled, in font units
/// (`orus`); `ends` holds the last point of each contour.
pub const Zone = struct {
    cur: [][2]i32 = &.{},
    org: [][2]i32 = &.{},
    orus: [][2]i32 = &.{},
    flags: []u8 = &.{},
    ends: []const u16 = &.{},

    pub fn count(self: *const Zone) usize {
        return self.cur.len;
    }

    /// The point a stack value names, as FreeType reads it: its low 16 bits; past the zone, an error.
    pub fn point(self: *const Zone, value: i32) error{Hint}!u16 {
        const index: u16 = @truncate(@as(u32, @bitCast(value)));
        if (index >= self.cur.len) return error.Hint;
        return index;
    }
};

/// The arrays of a zone of `n` points, kept by the caller.
pub const Points = struct {
    cur: std.ArrayList([2]i32) = .empty,
    org: std.ArrayList([2]i32) = .empty,
    orus: std.ArrayList([2]i32) = .empty,
    flags: std.ArrayList(u8) = .empty,

    pub fn deinit(self: *Points, gpa: std.mem.Allocator) void {
        self.cur.deinit(gpa);
        self.org.deinit(gpa);
        self.orus.deinit(gpa);
        self.flags.deinit(gpa);
    }

    /// `n` points at 0, untouched.
    pub fn reset(self: *Points, gpa: std.mem.Allocator, n: usize) std.mem.Allocator.Error!void {
        try self.cur.resize(gpa, n);
        try self.org.resize(gpa, n);
        try self.orus.resize(gpa, n);
        try self.flags.resize(gpa, n);
        @memset(self.cur.items, .{ 0, 0 });
        @memset(self.org.items, .{ 0, 0 });
        @memset(self.orus.items, .{ 0, 0 });
        @memset(self.flags.items, 0);
    }

    pub fn zone(self: *Points, ends: []const u16) Zone {
        return .{ .cur = self.cur.items, .org = self.org.items, .orus = self.orus.items, .flags = self.flags.items, .ends = ends };
    }
};
