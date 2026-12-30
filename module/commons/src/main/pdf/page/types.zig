//! The types of `pdf/page`: a page in lines of cells, and what puts it together. The functions are in the other files of
//! the directory; a type names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Glyph = @import("pdf/content/types.zig").Glyph;
const File = @import("pdf/document/types.zig").File;
const Dict = @import("pdf/object/types.zig").Dict;
const lines = @import("pdf/page/line.zig");
const words = @import("pdf/page/words.zig");

/// A value and where it starts and ends across the page, in whole points from its left edge.
pub const Cell = struct { left: i32, right: i32 = 0, text: []const u8 };

/// The cells at the same height of a page.
pub const Line = struct {
    /// From left to right; never empty.
    cells: []const Cell,

    pub const first = lines.first;
    pub const last = lines.last;
    pub const text = lines.text;
};

/// A line being put together from its glyphs, from left to right: the cells done are in `found`; the one still open, in
/// `text`, from `left` to `right`.
pub const Row = struct {
    a: Allocator,
    found: std.ArrayList(Cell) = .empty,
    text: std.ArrayList(u8) = .empty,
    left: f64 = 0,
    right: f64 = 0,
    /// The first blank glyph since the last one shown.
    blank: ?Glyph = null,

    pub const add = words.add;
    pub const close = words.close;
};

/// Walks the tree of pages, in order, adding the lines of each to `lines`.
pub const Reader = struct {
    file: File,
    lines: std.ArrayList(Line) = .empty,
    /// Of the page being read.
    glyphs: std.ArrayList(Glyph) = .empty,
    pages: usize = 0,
};

/// What a page takes from its parents: the resources, and the left edge of its box, in points.
pub const Inherited = struct { resources: Dict = .{}, left: f64 = 0 };
