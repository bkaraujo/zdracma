//! A glyph's outline in font units and its rasterization: scaled, its quadratic curves cut into segments, and its
//! coverage summed by `gfx/raster.zig`.
//!
//! The interface of `gfx/font/outline/`, for the rest of `gfx/`.
const rasterizer = @import("infrastructure/ui/gfx/font/outline/rasterizer.zig");
pub const max_pixel_size = rasterizer.max_pixel_size;
pub const max_side = rasterizer.max_side;
const types = @import("infrastructure/ui/gfx/font/outline/types.zig");
pub const Bitmap = types.Bitmap;
pub const Error = types.Error;
pub const Outline = types.Outline;
pub const Point = types.Point;
pub const Rasterizer = types.Rasterizer;
pub const Spec = types.Spec;
