//! The types of `gfx/font/hint/ops_points`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const ops_points = @import("infrastructure/ui/gfx/font/hint/ops_points/ops_points.zig");
const state = @import("infrastructure/ui/gfx/font/hint/state.zig");
const Zone = state.Zone;

/// The coordinate of a zone's points that `IUP` moves: 0 is x, 1 is y.
pub const Axis = struct { zone: *Zone, axis: u1 };

/// Two touched points in order of their font units: where they were, are, and were in font units.
pub const Span = struct {
    orus: [2]i32,
    org: [2]i32,
    cur: [2]i32,
    /// From font units to the current distance, 16.16; null when the points are at one place.
    scale: ?i32,

    pub const of = ops_points.of;
    pub const place = ops_points.place;
};
