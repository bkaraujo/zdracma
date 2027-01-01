//! The types of `gfx/raster`. The functions are in `raster.zig`; a type names the ones that are its methods.
const std = @import("std");

const raster = @import("infrastructure/ui/gfx/raster/raster.zig");

/// The cells of a bitmap, row after row, with two more at the end for what the last row spills; reused between glyphs.
pub const Accumulator = struct {
    cells: std.ArrayList(f32) = .empty,
    width: u32 = 0,
    height: u32 = 0,

    pub const deinit = raster.deinit;
    pub const reset = raster.reset;
    pub const segment = raster.segment;
    pub const clamp = raster.clamp;
    pub const coverage = raster.coverage;
};
