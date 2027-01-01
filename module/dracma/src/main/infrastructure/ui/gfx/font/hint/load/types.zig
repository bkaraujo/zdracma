//! The types of `gfx/font/hint/load`. The functions are in `load.zig`; a type names the ones that are its methods.
const std = @import("std");

const glyf = @import("infrastructure/ui/gfx/font/glyf.zig");
const machine = @import("infrastructure/ui/gfx/font/hint/interpreter.zig");
const load_of = @import("infrastructure/ui/gfx/font/hint/load/load.zig");
const state = @import("infrastructure/ui/gfx/font/hint/state.zig");
const outlines = @import("infrastructure/ui/gfx/font/outline.zig");

/// What reading a glyph fails with, or running its instructions.
pub const Error = glyf.Error || machine.Error;

/// The glyph so far, its points hinted in 26.6, and the memory of the zone being hinted.
pub const Work = struct {
    points: std.ArrayList([2]i32) = .empty,
    /// The on-curve flag of each point, which instructions may change.
    flags: std.ArrayList(u8) = .empty,
    ends: std.ArrayList(u16) = .empty,
    zone: state.Points = .{},
    /// The ends of the zone's contours, from its first point.
    zone_ends: std.ArrayList(u16) = .empty,
    /// A simple glyph as `glyf` reads it.
    outline: outlines.Outline = .{},
    /// Backward compatibility, which a glyph may end with `INSTCTRL` for itself and the components after.
    backward: bool = true,

    pub const deinit = load_of.deinit;
    pub const write = load_of.write;
};

/// A glyph of the font and its bytes in `glyf`.
pub const Glyph = struct { index: u16, data: []const u8 };

/// What changes in a run between a simple glyph and a composite one; `point_scale` as in `machine.Metrics`.
pub const Run = struct { composite: bool, point_scale: i32 };
