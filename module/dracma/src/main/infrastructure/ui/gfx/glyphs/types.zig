//! The types of `gfx/glyphs`. The functions are in `glyphs.zig`; a type names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const atlases = @import("infrastructure/ui/gfx/atlas.zig");
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const hinters = @import("infrastructure/ui/gfx/font/hint/hinter.zig");
const outlines = @import("infrastructure/ui/gfx/font/outline.zig");
const glyphs = @import("infrastructure/ui/gfx/glyphs/glyphs.zig");

/// The cache of one window; it owns the atlas and the hinters, not the fonts.
pub const Glyphs = struct {
    gpa: Allocator,
    /// By `FontId`.
    fonts: []const fonts.Font,
    /// By `FontId`: null for a font with no hints to run.
    hinters: []?hinters.Hinter,
    atlas: atlases.Atlas,
    rasterizer: outlines.Rasterizer = .{},
    outline: outlines.Outline = .{},
    /// Glyphs rasterized so far.
    rasterized: u32 = 0,

    pub const init = glyphs.init;
    pub const deinit = glyphs.deinit;
    pub const beginFrame = glyphs.beginFrame;
    pub const source = glyphs.source;
    pub const coverage = glyphs.coverage;
    pub const rasterize = glyphs.rasterize;
};
