//! The buffer a frame is drawn into: `0xAARRGGBB` premultiplied, in sRGB, in the native byte order (B, G, R, A on
//! little-endian), which is `WL_SHM_FORMAT_ARGB8888` and the 32-bit DIB of Win32. Blending is `src-over` in linear
//! light: the colors go to linear by table, are mixed there with the alpha and the coverage, and come back to sRGB.
//!
//! The interface of `gfx/cpu/surface/`, read as `gfx.cpu.surface`.
const blending = @import("infrastructure/ui/gfx/cpu/surface/blending.zig");
pub const div255 = blending.div255;
pub const over = blending.over;
pub const premultiply = blending.premultiply;
pub const to_linear = blending.to_linear;
pub const to_srgb = blending.to_srgb;
const types = @import("infrastructure/ui/gfx/cpu/surface/types.zig");
pub const Ink = types.Ink;
pub const Premultiplied = types.Premultiplied;
pub const Surface = types.Surface;
