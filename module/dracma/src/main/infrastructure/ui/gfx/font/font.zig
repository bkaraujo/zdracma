//! A TrueType font (outlines in `glyf`): its metrics, the glyph of each code point, kerning and outlines. Only reads
//! `data`, which must outlive the `Font`; a malformed font is `InvalidFont`, never a read outside it.
const std = @import("std");
const Allocator = std.mem.Allocator;

const bytes = @import("infrastructure/ui/gfx/font/bytes.zig");
pub const Error = bytes.Error;
const cmap = @import("infrastructure/ui/gfx/font/cmap.zig");
const glyf = @import("infrastructure/ui/gfx/font/glyf.zig");
const hint_tables = @import("infrastructure/ui/gfx/font/hint/tables.zig");
const kern = @import("infrastructure/ui/gfx/font/kern.zig");
const outlines = @import("infrastructure/ui/gfx/font/outline.zig");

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

    pub fn parse(data: []const u8) Error!Font {
        const directory: Directory = try .read(data);
        const head = try directory.table("head");
        const hhea = try directory.table("hhea");
        const units_per_em = try bytes.int(u16, head, 18);
        if (units_per_em < 16 or units_per_em > 16384) return error.InvalidFont;
        const glyph_count = try bytes.int(u16, try directory.table("maxp"), 4);
        const long_metrics = try bytes.int(u16, hhea, 34);
        if (long_metrics == 0 or long_metrics > glyph_count) return error.InvalidFont;
        const metrics_size = 4 * @as(u64, long_metrics) + 2 * @as(u64, glyph_count - long_metrics);
        return .{
            .units_per_em = units_per_em,
            .ascender = try bytes.int(i16, hhea, 4),
            .descender = try bytes.int(i16, hhea, 6),
            .line_gap = try bytes.int(i16, hhea, 8),
            .glyph_count = glyph_count,
            .long_metrics = long_metrics,
            .hmtx = try bytes.slice(try directory.table("hmtx"), 0, metrics_size),
            .cmap = try cmap.choose(try directory.table("cmap")),
            .glyphs = try .init(try directory.table("loca"), try directory.table("glyf"), glyph_count, try longLoca(head)),
            .kern = try kern.parse(try directory.find("kern")),
            .hinting = try hinting(directory, hhea),
        };
    }

    /// The glyph of `code_point`; 0 (`.notdef`) when the font has none.
    pub fn glyphIndex(self: *const Font, code_point: u21) u16 {
        const glyph = cmap.lookup(self.cmap, code_point) catch 0;
        return if (glyph < self.glyph_count) glyph else 0;
    }

    /// Past the long metrics, a glyph has the last advance and its own left bearing.
    pub fn metrics(self: *const Font, glyph: u16) Error!HMetrics {
        if (glyph >= self.glyph_count) return error.InvalidFont;
        const long = self.long_metrics;
        const advance = 4 * @as(u64, @min(glyph, long - 1));
        const bearing = if (glyph < long) 4 * @as(u64, glyph) + 2 else 4 * @as(u64, long) + 2 * @as(u64, glyph - long);
        return .{ .advance = try bytes.int(u16, self.hmtx, advance), .left_bearing = try bytes.int(i16, self.hmtx, bearing) };
    }

    /// The adjustment of the pen between two glyphs, in font units; 0 when the pair has none.
    pub fn kerning(self: *const Font, left: u16, right: u16) i16 {
        const table = self.kern orelse return 0;
        return table.value(left, right);
    }

    /// Null for a glyph with no outline, as the space.
    pub fn box(self: *const Font, glyph: u16) Error!?Box {
        const data = try self.glyphs.data(glyph);
        if (data.len == 0) return null;
        const values = try bytes.slice(data, 2, 8);
        // The value `n` of the box, 16-bit big-endian.
        const read = struct {
            fn at(slice: []const u8, comptime n: usize) i16 {
                return std.mem.readInt(i16, slice[2 * n ..][0..2], .big);
            }
        }.at;
        return .{ .x_min = read(values, 0), .y_min = read(values, 1), .x_max = read(values, 2), .y_max = read(values, 3) };
    }

    /// The contours of `glyph`, in place of what `out` had.
    pub fn outline(self: *const Font, gpa: Allocator, glyph: u16, out: *outlines.Outline) glyf.Error!void {
        out.clear();
        try glyf.load(gpa, self.glyphs, glyph, out, 0);
    }
};

fn hinting(directory: Directory, hhea: []const u8) Error!?hint_tables.Tables {
    return hint_tables.parse(.{
        .maxp = try directory.table("maxp"),
        .hhea = hhea,
        .os2 = try directory.find("OS/2"),
        .fpgm = try directory.find("fpgm"),
        .prep = try directory.find("prep"),
        .cvt = try directory.find("cvt "),
    });
}

/// Whether `loca` has 32-bit offsets.
fn longLoca(head: []const u8) Error!bool {
    return switch (try bytes.int(i16, head, 50)) {
        0 => false,
        1 => true,
        else => error.InvalidFont,
    };
}

/// The table directory: version, then a record of tag, checksum, offset and length per table.
const Directory = struct {
    data: []const u8,
    count: u16,

    fn read(data: []const u8) Error!Directory {
        switch (try bytes.int(u32, data, 0)) {
            0x00010000, 0x74727565 => {},
            0x4F54544F => return error.UnsupportedFont,
            else => return error.InvalidFont,
        }
        return .{ .data = data, .count = try bytes.int(u16, data, 4) };
    }

    fn find(self: Directory, comptime tag: *const [4]u8) Error!?[]const u8 {
        const wanted = std.mem.readInt(u32, tag, .big);
        for (0..self.count) |n| {
            const record = 12 + 16 * @as(u64, n);
            if (try bytes.int(u32, self.data, record) != wanted) continue;
            return try bytes.slice(self.data, try bytes.int(u32, self.data, record + 8), try bytes.int(u32, self.data, record + 12));
        }
        return null;
    }

    fn table(self: Directory, comptime tag: *const [4]u8) Error![]const u8 {
        return try self.find(tag) orelse error.InvalidFont;
    }
};
