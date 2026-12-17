//! An interpreter of TrueType instructions on a made-up glyph, to run short programs byte by byte.
const machine = @import("infrastructure/ui/gfx/font/hint/interpreter.zig");
const state = @import("infrastructure/ui/gfx/font/hint/state.zig");

/// The points of a zone, up to 8.
pub const Points = struct {
    cur: [8][2]i32 = @splat(.{ 0, 0 }),
    org: [8][2]i32 = @splat(.{ 0, 0 }),
    orus: [8][2]i32 = @splat(.{ 0, 0 }),
    flags: [8]u8 = @splat(0),

    fn zone(self: *Points, n: usize, ends: []const u16) state.Zone {
        return .{ .cur = self.cur[0..n], .org = self.org[0..n], .orus = self.orus[0..n], .flags = self.flags[0..n], .ends = ends };
    }
};

/// The glyph: two contours, a square of 10 pixels and a smaller one inside, in 26.6.
pub const square = [8][2]i32{
    .{ 0, 0 },     .{ 640, 0 },   .{ 640, 640 }, .{ 0, 640 },
    .{ 128, 128 }, .{ 512, 128 }, .{ 512, 512 }, .{ 128, 512 },
};

/// Control values 0 to 4, in 26.6.
pub const control_values = [5]i32{ 0, 64, 100, -64, 640 };

pub const Machine = struct {
    values: [64]i32 = @splat(0),
    defs: [4]machine.Def = @splat(.{}),
    functions: machine.Functions = .{ .defs = &.{} },
    cvt: [5]i32 = control_values,
    storage: [4]i32 = @splat(0),
    /// The twilight zone (4 points) and the glyph's.
    points: [2]Points = .{ .{}, .{} },
    ends: [2]u16 = .{ 3, 7 },
    ex: machine.Exec = undefined,

    /// With `glyph` in place and as original points, in font units at a scale of 1, and the default graphics state;
    /// `self` must not move after.
    pub fn init(self: *Machine, glyph: []const [2]i32) void {
        for (glyph, 0..) |point, n| {
            self.points[1].cur[n] = point;
            self.points[1].org[n] = point;
            self.points[1].orus[n] = point;
        }
        self.functions = .{ .defs = &self.defs };
        self.ex = .{
            .stack = .{ .values = &self.values },
            .functions = &self.functions,
            .zones = .{ self.points[0].zone(4, &.{}), self.points[1].zone(glyph.len, if (glyph.len == 8) &self.ends else &.{}) },
            .cvt = &self.cvt,
            .storage = &self.storage,
            .metrics = .{ .ppem = 12, .scale = 0x10000, .point_scale = 0x10000 },
        };
    }

    /// Runs `code` as the glyph's instructions.
    pub fn run(self: *Machine, code: []const u8) machine.Error!void {
        return self.runIn(.glyph, code);
    }

    pub fn runIn(self: *Machine, range: machine.Range, code: []const u8) machine.Error!void {
        self.ex.program.codes[@intFromEnum(range)] = code;
        return self.ex.run(range);
    }

    /// The stack after the run.
    pub fn stack(self: *const Machine) []const i32 {
        return self.values[0..self.ex.stack.top];
    }

    pub fn cur(self: *const Machine, zone: u1, point: usize) [2]i32 {
        return self.points[zone].cur[point];
    }
};
