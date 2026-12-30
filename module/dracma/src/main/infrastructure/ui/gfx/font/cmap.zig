//! The `cmap` table: from code point to glyph, by the subtable of format 4 or 12 of a Unicode encoding.
const std = @import("std");

const bytes = @import("infrastructure/ui/gfx/font/bytes.zig");

/// The formats read: 4 (up to U+FFFF) and 12 (all of Unicode).
pub const Format = enum { four, twelve };

/// The subtable in use: `data` goes from its start to the end of the `cmap` table, inside the font's bytes.
pub const Subtable = struct { format: Format, data: []const u8 };

/// The best subtable: (3,10) format 12, then (0,4) format 12, (3,1) format 4 and (0,3) format 4.
pub fn choose(table: []const u8) bytes.Error!Subtable {
    const count = try bytes.int(u16, table, 2);
    var best: ?Subtable = null;
    var best_rank: u8 = 0;
    for (0..count) |n| {
        const record = 4 + @as(u64, n) * 8;
        const offset = try bytes.int(u32, table, record + 4);
        const format = try bytes.int(u16, table, offset);
        const key = try bytes.int(u32, table, record);
        const found = rank(key, format);
        if (found > best_rank) {
            best_rank = found;
            const data = try bytes.slice(table, offset, table.len - offset);
            best = .{ .format = if (format == 12) .twelve else .four, .data = data };
        }
    }
    return best orelse error.UnsupportedFont;
}

/// `key`: platform in the high half, encoding in the low one.
fn rank(key: u32, format: u16) u8 {
    return switch (@as(u64, key) << 16 | format) {
        3 << 32 | 10 << 16 | 12 => 4,
        0 << 32 | 4 << 16 | 12 => 3,
        3 << 32 | 1 << 16 | 4 => 2,
        0 << 32 | 3 << 16 | 4 => 1,
        else => 0,
    };
}

/// The glyph of `code_point`, 0 when it has none; an error when the subtable is cut short.
pub fn lookup(subtable: Subtable, code_point: u21) bytes.Error!u16 {
    return switch (subtable.format) {
        .four => four(subtable.data, code_point),
        .twelve => twelve(subtable.data, code_point),
    };
}

/// Segments of consecutive code points; the glyph is the code point plus a delta, or read from an array.
fn four(data: []const u8, code_point: u21) bytes.Error!u16 {
    if (code_point > 0xFFFF) return 0;
    const twice = try bytes.int(u16, data, 6);
    const count = twice / 2;
    var low: u32 = 0;
    var high: u32 = count;
    while (low < high) {
        const middle = (low + high) / 2;
        if (try bytes.int(u16, data, 14 + 2 * middle) < code_point) low = middle + 1 else high = middle;
    }
    if (low == count) return 0;
    const start = try bytes.int(u16, data, 16 + twice + 2 * low);
    if (start > code_point) return 0;
    const delta = try bytes.int(u16, data, 16 + 2 * @as(u64, twice) + 2 * low);
    const range_at = 16 + 3 * @as(u64, twice) + 2 * low;
    const range = try bytes.int(u16, data, range_at);
    if (range == 0) return @truncate(code_point +% delta);
    const glyph = try bytes.int(u16, data, range_at + range + 2 * (code_point - start));
    if (glyph == 0) return 0;
    return glyph +% delta;
}

/// Groups of consecutive code points with consecutive glyphs.
fn twelve(data: []const u8, code_point: u21) bytes.Error!u16 {
    const count = try bytes.int(u32, data, 12);
    var low: u32 = 0;
    var high: u32 = count;
    while (low < high) {
        const middle = low + (high - low) / 2;
        if (try bytes.int(u32, data, 16 + 12 * @as(u64, middle) + 4) < code_point) low = middle + 1 else high = middle;
    }
    if (low == count) return 0;
    const group = 16 + 12 * @as(u64, low);
    const start = try bytes.int(u32, data, group);
    if (start > code_point) return 0;
    const first = try bytes.int(u32, data, group + 8);
    return @intCast(@min(@as(u64, first) + code_point - start, 0xFFFF));
}
