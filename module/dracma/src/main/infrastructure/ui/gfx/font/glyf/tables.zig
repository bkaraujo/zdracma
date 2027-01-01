//! The methods of `Tables`.
const bytes = @import("infrastructure/ui/gfx/font/bytes.zig");
const types = @import("infrastructure/ui/gfx/font/glyf/types.zig");
const Tables = types.Tables;

pub fn init(loca: []const u8, glyf: []const u8, count: u16, long: bool) bytes.Error!Tables {
    const size: u64 = if (long) 4 else 2;
    return .{ .glyf = glyf, .loca = try bytes.slice(loca, 0, (@as(u64, count) + 1) * size), .long = long, .count = count };
}

/// The bytes of `glyph`; none for a glyph with no outline.
pub fn data(self: Tables, glyph: u16) bytes.Error![]const u8 {
    if (glyph >= self.count) return error.InvalidFont;
    const start = try offset(self, glyph);
    const end = try offset(self, @as(u32, glyph) + 1);
    if (end < start) return error.InvalidFont;
    return bytes.slice(self.glyf, start, end - start);
}

fn offset(self: Tables, glyph: u32) bytes.Error!u64 {
    if (self.long) return try bytes.int(u32, self.loca, 4 * @as(u64, glyph));
    return @as(u64, try bytes.int(u16, self.loca, 2 * @as(u64, glyph))) * 2;
}
