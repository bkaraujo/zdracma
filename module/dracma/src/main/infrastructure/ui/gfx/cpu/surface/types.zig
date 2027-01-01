//! The types of `gfx/cpu/surface`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const blending = @import("infrastructure/ui/gfx/cpu/surface/blending.zig");
const surface = @import("infrastructure/ui/gfx/cpu/surface/surface.zig");

/// `0xAARRGGBB`, premultiplied.
pub const Premultiplied = u32;

/// A color in linear light, 16 bits a channel, not premultiplied; alpha 0..255.
pub const Ink = struct {
    r: u32,
    g: u32,
    b: u32,
    a: u32,

    pub const of = blending.of;
    pub const ofPixel = blending.ofPixel;
};

/// Pixels, `width` × `height`, `stride` pixels apart from one row to the next; the excess of a row is never touched.
pub const Surface = struct {
    pixels: []u32,
    width: u32,
    height: u32,
    stride: u32,

    pub const rect = surface.rect;
    pub const row = surface.row;
    pub const clear = surface.clear;
    pub const blendSpan = surface.blendSpan;
    pub const blendSolid = surface.blendSolid;
    pub const blendPixel = surface.blendPixel;
};
