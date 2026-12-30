//! The sizes of text in one font with no shaping: code points from UTF-8, one glyph each, moved by advance and kerning.
//! Lengths are 26.6 (`Fixed`, 64 = 1 px) at `size · scale / 120`; every sum here is the same that `layout` makes.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const Font = fonts.Font;

/// `size` in 1/64 px logical, `scale` in 1/120: the same as in a `GlyphKey`.
pub const Style = struct { font: commands.FontId, size: u16, scale: u16 };

/// Physical pixels, rounded out: from the top of a line to its baseline, from the baseline down, and line to line.
pub const LineMetrics = struct { ascent: i32, descent: i32, height: i32 };

/// The largest em the rasterizer draws, 26.6; larger sizes measure as this one.
const max_pixel_size: i64 = 1024 * 64;

/// U+FFFD, in place of the bytes that are not UTF-8.
pub const replacement: u21 = 0xFFFD;

/// The em in physical pixels, 26.6.
pub fn pixelSize(style: Style) i64 {
    return @min(@divFloor(@as(i64, style.size) * style.scale, 120), max_pixel_size);
}

/// `units` of the font at the style's size, 26.6, rounded down.
pub fn scaled(font: *const Font, style: Style, units: i32) i64 {
    return @divFloor(units * pixelSize(style), font.units_per_em);
}

/// `units` of the font at the style's size, 26.6, rounded up.
pub fn scaledUp(font: *const Font, style: Style, units: i32) i64 {
    return -@divFloor(-units * pixelSize(style), font.units_per_em);
}

/// The whole pixel at or after a length in 26.6, kept within `i32`.
pub fn pixelsUp(length: i64) i32 {
    return std.math.lossyCast(i32, (length + commands.one - 1) >> 6);
}

pub fn lineMetrics(font: *const Font, style: Style) LineMetrics {
    const ascent = pixelsUp(scaledUp(font, style, font.ascender));
    const descent = pixelsUp(scaledUp(font, style, -@as(i32, font.descender)));
    const gap = pixelsUp(scaledUp(font, style, @max(font.line_gap, 0)));
    return .{ .ascent = ascent, .descent = descent, .height = ascent +| descent +| gap };
}

/// The code point at `index.*`, which moves past it. A byte that does not start a valid sequence, or a sequence cut
/// short or malformed, gives U+FFFD and moves one byte: text from people and files is never an error.
pub fn next(text: []const u8, index: *usize) u21 {
    const at = index.*;
    index.* += 1;
    const length = std.unicode.utf8ByteSequenceLength(text[at]) catch return replacement;
    if (length > text.len - at) return replacement;
    const code_point = std.unicode.utf8Decode(text[at..][0..length]) catch return replacement;
    index.* = at + length;
    return code_point;
}

/// The glyph a code point draws with: a tab as a space, U+FFFD as `.notdef` when the font lacks it.
pub fn glyphOf(font: *const Font, code_point: u21) u16 {
    return font.glyphIndex(if (code_point == '\t') ' ' else code_point);
}

/// How far the pen moves for `glyph`, 26.6.
pub fn advance(font: *const Font, style: Style, glyph: u16) fonts.Error!i64 {
    return scaled(font, style, (try font.metrics(glyph)).advance);
}

/// The kerning between two glyphs, 26.6.
pub fn kerning(font: *const Font, style: Style, left: u16, right: u16) i64 {
    return scaled(font, style, font.kerning(left, right));
}

/// The width of `text` as one line, in physical pixels rounded up: line breaks are glyphs like any other.
pub fn measure(font: *const Font, style: Style, text: []const u8) fonts.Error!i32 {
    var pen: i64 = 0;
    var previous: ?u16 = null;
    var index: usize = 0;
    while (index < text.len) {
        const glyph = glyphOf(font, next(text, &index));
        if (previous) |left| pen += kerning(font, style, left, glyph);
        pen += try advance(font, style, glyph);
        previous = glyph;
    }
    return pixelsUp(pen);
}
