//! The functions of `gfx/font/hint/state`; the types name the ones that are their methods.
const std = @import("std");

const types = @import("infrastructure/ui/gfx/font/hint/state/types.zig");
const Points = types.Points;
const Vector = types.Vector;
const Zone = types.Zone;

pub const y_axis: Vector = .{ 0, 0x4000 };

/// Bits of the flags of a point: it is on the curve; an instruction moved it in x; one moved it in y.
pub const on_curve: u8 = 1;
pub const touched_x: u8 = 8;
pub const touched_y: u8 = 16;

pub fn count(self: *const Zone) usize {
    return self.cur.len;
}

/// The point a stack value names, as FreeType reads it: its low 16 bits; past the zone, an error.
pub fn point(self: *const Zone, value: i32) error{Hint}!u16 {
    const index: u16 = @truncate(@as(u32, @bitCast(value)));
    if (index >= self.cur.len) return error.Hint;
    return index;
}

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
