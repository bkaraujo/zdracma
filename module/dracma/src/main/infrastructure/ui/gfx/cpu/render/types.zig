//! The types of `gfx/cpu/render`. The functions are in the other files of the directory; a type names the ones that are
//! its methods.
const commands = @import("infrastructure/ui/gfx/commands.zig");
const Rect = commands.Rect;
const axis = @import("infrastructure/ui/gfx/cpu/render/axis.zig");
const render_of = @import("infrastructure/ui/gfx/cpu/render/render.zig");
const sources = @import("infrastructure/ui/gfx/sources.zig");

/// Where the glyphs and the images come from, and the color each dirty rectangle is cleared with.
pub const Sources = struct {
    glyphs: sources.GlyphSource,
    images: sources.ImageSource,
    background: commands.Color,
};

/// The last opaque square-cornered fills of a list that take at least an eighth of the area drawn: what comes before one
/// of them and is inside it is never seen.
pub const Covers = struct {
    /// A fill by its place in the list, and what of it the clip lets show.
    const Cover = struct { index: usize = 0, rect: Rect = .empty };

    items: [4]Cover = @splat(.{}),
    count: usize = 0,

    pub const of = render_of.of;
    pub const hide = render_of.hide;
};

/// Where a destination pixel falls in the image, along one axis: the two source pixels and the weight of the second,
/// in 1/256.
pub const Sample = struct { first: u32, second: u32, weight: u32 };

/// One axis of an image scaled: where it starts and how long it is in the surface (`dest`), and its size in the source.
pub const Axis = struct {
    start: i32,
    dest: i64,
    size: u32,

    pub const of = axis.of;
    pub const sample = axis.sample;
};
