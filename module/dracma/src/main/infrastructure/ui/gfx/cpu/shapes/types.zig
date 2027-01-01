//! The types of `gfx/cpu/shapes`. The functions are in the other files of the directory; a type names the ones that are
//! its methods.
const commands = @import("infrastructure/ui/gfx/commands.zig");
const Color = commands.Color;
const bands = @import("infrastructure/ui/gfx/cpu/shapes/band.zig");
const ring = @import("infrastructure/ui/gfx/cpu/shapes/ring.zig");
const shapes = @import("infrastructure/ui/gfx/cpu/shapes/shapes.zig");
const surfaces = @import("infrastructure/ui/gfx/cpu/surface.zig");
const Surface = surfaces.Surface;

/// A rounded rectangle: edges and radius in pixels. A radius under half a pixel is half a pixel, which covers the
/// pixels inside whole and nothing outside.
pub const Rounded = struct {
    left: f32,
    top: f32,
    right: f32,
    bottom: f32,
    radius: f32,

    pub const of = shapes.of;
    pub const at = shapes.at;
};

/// What a border covers: the outer shape less the inner one.
pub const Ring = struct {
    outer: Rounded,
    inner: Rounded,

    pub const at = ring.at;
};

/// The line as a band: unit direction, length and half width, all in pixels.
pub const Band = struct {
    x: f32,
    y: f32,
    dx: f32,
    dy: f32,
    length: f32,
    width: f32,

    pub const of = bands.of;
    pub const at = bands.at;
};

/// Where and in what color.
pub const Pen = struct { surface: Surface, color: Color };
