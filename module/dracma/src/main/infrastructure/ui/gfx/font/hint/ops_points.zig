//! `IUP`, which moves the points no instruction touched along with their neighbours, and the exceptions at one size:
//! `DELTAP` for points and `DELTAC` for control values.
//!
//! The interface of `gfx/font/hint/ops_points/`, for the rest of `gfx/`.
const ops_points = @import("infrastructure/ui/gfx/font/hint/ops_points/ops_points.zig");
pub const entries = ops_points.entries;
