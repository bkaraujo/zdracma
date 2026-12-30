//! The glyphs of a page as lines of cells: a gap wider than 1.8 spaces starts a new cell, a narrower one is a space
//! inside it, as the reader of the Java does.
const std = @import("std");
const Allocator = std.mem.Allocator;

const cells = @import("pdf/cells.zig");
const show = @import("pdf/show.zig");
const Glyph = show.Glyph;

/// How many widths of a space part two cells.
const gap = 1.8;
/// A gap of more than this part of a space parts two words.
const word_gap = 0.3;
/// A blank this many spaces before a glyph, or less, starts its cell: some columns are told apart only by it.
const lead_gap = 4;

/// A line being put together from its glyphs, from left to right: the cells done are in `found`; the one still open, in
/// `text`, from `left` to `right`.
const Row = struct {
    a: Allocator,
    found: std.ArrayList(cells.Cell) = .empty,
    text: std.ArrayList(u8) = .empty,
    left: f64 = 0,
    right: f64 = 0,
    /// The first blank glyph since the last one shown.
    blank: ?Glyph = null,

    fn add(self: *Row, glyph: Glyph) Allocator.Error!void {
        if (std.mem.trim(u8, glyph.text, " \u{a0}").len == 0) {
            self.blank = self.blank orelse glyph;
            return;
        }
        const space = @max(glyph.space, 1);
        const start = self.startOf(glyph, space);
        const distance = start - self.right;
        if (self.text.items.len > 0 and distance > space * gap) try self.close();
        if (self.text.items.len == 0) {
            self.left = start;
        } else if (self.blank != null or distance > space * word_gap) try self.text.append(self.a, ' ');
        try self.text.appendSlice(self.a, glyph.text);
        self.blank = null;
        self.right = glyph.end;
    }

    /// Where the glyph starts: at the blank that leads it, when it stands apart from the text before.
    fn startOf(self: *const Row, glyph: Glyph, space: f64) f64 {
        const blank = self.blank orelse return glyph.x;
        if (glyph.x - blank.end > space * lead_gap) return glyph.x;
        if (self.text.items.len > 0 and blank.x - self.right <= space * word_gap) return glyph.x;
        return blank.x;
    }

    fn close(self: *Row) Allocator.Error!void {
        if (self.text.items.len == 0) return;
        const left = rounded(self.left);
        try self.found.append(self.a, .{ .left = left, .right = rounded(self.right), .text = try self.text.toOwnedSlice(self.a) });
    }
};

/// Within what a page may measure.
fn rounded(value: f64) i32 {
    return @intFromFloat(std.math.clamp(@round(value), -100000, 100000));
}

fn above(_: void, a: Glyph, b: Glyph) bool {
    return a.y > b.y;
}

fn before(_: void, a: Glyph, b: Glyph) bool {
    return a.x < b.x;
}

/// Whether the glyph is of the line that started at `first`: their heights overlap by half.
fn level(first: Glyph, glyph: Glyph) bool {
    return first.y - glyph.y < @max(first.height, glyph.height, 1) * 0.5;
}

/// Appends the lines of the glyphs of a page, from the top; `glyphs` is sorted in place.
pub fn lines(a: Allocator, glyphs: []Glyph, into: *std.ArrayList(cells.Line)) Allocator.Error!void {
    std.mem.sort(Glyph, glyphs, {}, above);
    var start: usize = 0;
    for (1..glyphs.len + 1) |end| {
        if (end < glyphs.len and level(glyphs[start], glyphs[end])) continue;
        const row = glyphs[start..end];
        std.mem.sort(Glyph, row, {}, before);
        var built: Row = .{ .a = a };
        for (row) |glyph| try built.add(glyph);
        try built.close();
        if (built.found.items.len > 0) try into.append(a, .{ .cells = built.found.items });
        start = end;
    }
}
