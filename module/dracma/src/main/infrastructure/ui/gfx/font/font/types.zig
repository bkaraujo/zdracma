//! The types of `gfx/font/font`. The functions are in the other files of the directory; a type names the ones that are
//! its methods.
const cmap = @import("infrastructure/ui/gfx/font/cmap.zig");
const directorys = @import("infrastructure/ui/gfx/font/font/directory.zig");
const font = @import("infrastructure/ui/gfx/font/font/font.zig");
const glyf = @import("infrastructure/ui/gfx/font/glyf.zig");
const hint_tables = @import("infrastructure/ui/gfx/font/hint/tables.zig");
const kern = @import("infrastructure/ui/gfx/font/kern.zig");

/// Horizontal metrics in font units: how far the pen moves, and where the outline starts from it.
pub const HMetrics = struct { advance: u16, left_bearing: i16 };

/// The box of a glyph's outline in font units, y up.
pub const Box = struct { x_min: i16, y_min: i16, x_max: i16, y_max: i16 };

/// Measures are in font units, `units_per_em` to the em; the slices point into the font's bytes.
pub const Font = struct {
    units_per_em: u16,
    ascender: i16,
    descender: i16,
    line_gap: i16,
    glyph_count: u16,
    long_metrics: u16,
    hmtx: []const u8,
    cmap: cmap.Subtable,
    glyphs: glyf.Tables,
    kern: ?kern.Table,
    /// For the interpreter of the hints; null without `maxp` 1.0.
    hinting: ?hint_tables.Tables,

    pub const parse = font.parse;
    pub const glyphIndex = font.glyphIndex;
    pub const metrics = font.metrics;
    pub const kerning = font.kerning;
    pub const box = font.box;
    pub const outline = font.outline;
};

/// The table directory: version, then a record of tag, checksum, offset and length per table.
pub const Directory = struct {
    data: []const u8,
    count: u16,

    pub const read = directorys.read;
    pub const find = directorys.find;
    pub const table = directorys.table;
};
