//! What a backend asks for while drawing a list: the coverage of a glyph and the pixels of an image. Extension points
//! as `{ context, fn }`, like the `Channel` of the logger.
const commands = @import("infrastructure/ui/gfx/commands.zig");

/// A glyph's coverage, 0..255 a pixel; `left` and `top` place its top left corner from the pen position.
pub const Coverage = struct {
    pixels: []const u8,
    width: u16,
    height: u16,
    stride: u16,
    left: i16,
    top: i16,
};

/// Where a backend gets the glyphs; in the app, the cache of `glyphs.zig`.
pub const GlyphSource = struct {
    context: *anyopaque,
    coverageFn: *const fn (context: *anyopaque, key: commands.GlyphKey) ?Coverage,

    /// Null when there is nothing to draw: the backend leaves the glyph out.
    pub fn coverage(self: GlyphSource, key: commands.GlyphKey) ?Coverage {
        return self.coverageFn(self.context, key);
    }
};

/// Premultiplied `0xAARRGGBB`; `stride` in pixels.
pub const ImagePixels = struct {
    pixels: []const u32,
    width: u32,
    height: u32,
    stride: u32,
};

/// Where a backend gets the images; in the app, `images.zig`.
pub const ImageSource = struct {
    context: *anyopaque,
    pixelsFn: *const fn (context: *anyopaque, id: commands.ImageId) ?ImagePixels,

    /// Null when the image is not there: the backend leaves it out.
    pub fn pixels(self: ImageSource, id: commands.ImageId) ?ImagePixels {
        return self.pixelsFn(self.context, id);
    }
};
