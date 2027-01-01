//! The types of `gfx/text/layout`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const Rect = commands.Rect;
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const Font = fonts.Font;
const builders = @import("infrastructure/ui/gfx/text/layout/builder.zig");
const layout_of = @import("infrastructure/ui/gfx/text/layout/layout.zig");
const measures = @import("infrastructure/ui/gfx/text/measure.zig");
const Style = measures.Style;

/// Where a line goes in `max_width`, or in the widest line without one.
pub const Align = enum { left, center, right };

/// How a text is broken, cut and aligned.
pub const Options = struct {
    /// Physical pixels; null is one line with no limit. Zero or less: nothing fits, so one line, empty or an ellipsis.
    max_width: ?i32 = null,
    /// 0 is no limit.
    max_lines: u16 = 0,
    wrap: bool = true,
    /// On the last line kept, when text is left out or the line does not fit.
    ellipsis: bool = true,
    alignment: Align = .left,
};

/// A glyph to draw: pen at `x` and `subpixel` quarters, baseline at `y`, and the pixels it may touch; relative to the
/// top left of the block.
pub const Placed = struct { glyph: u16, x: i32, y: i32, subpixel: u2, bounds: Rect };

/// `width`: of the widest line; `height`: of all the lines; `truncated`: text left out or wider than `max_width`.
pub const Laid = struct { glyphs: []const Placed, width: i32, height: i32, lines: u16, truncated: bool };

/// What a code point is to the line: a tab is a space, "\r" a newline.
pub const Kind = enum { glyph, space, newline };

/// A code point: its glyph, how far it moves the pen and the kerning with the one before it, 26.6.
pub const Item = struct { glyph: u16, kind: Kind, advance: i64, kern: i64 };

/// Items `[start, end)`, the pen after them (and after the ellipsis, when it has one).
pub const Line = struct { start: usize, end: usize, width: i64, ellipsis: bool };

/// "…", or "..." in a font without it.
pub const Ellipsis = struct {
    glyph: u16,
    count: u8,
    advance: i64,
    /// Kerning between two of its glyphs.
    between: i64,
    width: i64,

    pub const of = layout_of.of;
};

/// Where a line stops: `end` of its items, `next` where the next starts, `forced` by a line break.
pub const Break = struct { end: usize, next: usize, forced: bool };

/// The work of one `layout`: it breaks the items into lines, then places the glyphs. Lives in the scratch arena.
pub const Builder = struct {
    font: *const Font,
    style: Style,
    options: Options,
    items: []const Item,
    ellipsis: Ellipsis,
    /// `max_width` in 26.6.
    limit: i64,
    /// Where lines break: `limit`, or none without wrapping.
    wrap_limit: i64,
    most: usize,
    lines: std.ArrayList(Line) = .empty,
    truncated: bool = false,

    pub const breakLines = builders.breakLines;
    pub const place = builders.place;
};
