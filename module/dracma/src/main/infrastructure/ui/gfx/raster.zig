//! Coverage of closed outlines by signed area (the algorithm of font-rs): each segment adds, to the cells it crosses,
//! how much of each cell lies to its right; the running sum along the rows is the winding coverage of each pixel.
//! In `f32` with no fused multiply-add, so the same input gives the same pixels on every target.
//!
//! The interface of `gfx/raster/`, for the rest of `gfx/`.
const types = @import("infrastructure/ui/gfx/raster/types.zig");
pub const Accumulator = types.Accumulator;
