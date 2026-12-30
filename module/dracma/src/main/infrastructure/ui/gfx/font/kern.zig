//! The `kern` table, version 0: the pairs of the horizontal subtables of format 0, summed. Version 1 (Apple) and the
//! subtables of minimum, cross-stream or override values are left out.
const std = @import("std");

const bytes = @import("infrastructure/ui/gfx/font/bytes.zig");

/// Subtables kept; more are left out.
pub const max_subtables = 4;

/// The pairs of each subtable kept, 6 bytes each and sorted, inside the font's bytes.
pub const Table = struct {
    pairs: [max_subtables][]const u8 = undefined,
    count: u8 = 0,

    /// The adjustment between two glyphs, in font units; 0 when no subtable has the pair.
    pub fn value(self: *const Table, left: u16, right: u16) i16 {
        const key = @as(u32, left) << 16 | right;
        var sum: i32 = 0;
        for (self.pairs[0..self.count]) |pairs| sum += find(pairs, key);
        return @intCast(std.math.clamp(sum, std.math.minInt(i16), std.math.maxInt(i16)));
    }
};

/// The subtables of `data`, null when there is no table or it is not version 0.
pub fn parse(data: ?[]const u8) bytes.Error!?Table {
    const table = data orelse return null;
    if (try bytes.int(u16, table, 0) != 0) return null;
    const count = try bytes.int(u16, table, 2);
    var result: Table = .{};
    var at: u64 = 4;
    for (0..count) |_| {
        const length = try bytes.int(u16, table, at + 2);
        // Format 0 in the high byte; in the low one, horizontal and none of minimum, cross-stream and override.
        const coverage = try bytes.int(u16, table, at + 4);
        if (coverage == 1 and result.count < max_subtables) {
            const pairs = try bytes.int(u16, table, at + 6);
            result.pairs[result.count] = try bytes.slice(table, at + 14, @as(u64, pairs) * 6);
            result.count += 1;
        }
        at += length;
    }
    return result;
}

/// Binary search of the pair `key` (left glyph in the high half) in the sorted pairs of 6 bytes.
fn find(pairs: []const u8, key: u32) i16 {
    var low: usize = 0;
    var high = pairs.len / 6;
    while (low < high) {
        const middle = (low + high) / 2;
        const entry = pairs[middle * 6 ..][0..6];
        const found = std.mem.readInt(u32, entry[0..4], .big);
        if (found == key) return std.mem.readInt(i16, entry[4..6], .big);
        if (found < key) low = middle + 1 else high = middle;
    }
    return 0;
}
