//! The methods of `Directory`.
const std = @import("std");

const bytes = @import("infrastructure/ui/gfx/font/bytes.zig");
const Error = bytes.Error;
const types = @import("infrastructure/ui/gfx/font/font/types.zig");
const Directory = types.Directory;

pub fn read(data: []const u8) Error!Directory {
    switch (try bytes.int(u32, data, 0)) {
        0x00010000, 0x74727565 => {},
        0x4F54544F => return error.UnsupportedFont,
        else => return error.InvalidFont,
    }
    return .{ .data = data, .count = try bytes.int(u16, data, 4) };
}

pub fn find(self: Directory, comptime tag: *const [4]u8) Error!?[]const u8 {
    const wanted = std.mem.readInt(u32, tag, .big);
    for (0..self.count) |n| {
        const record = 12 + 16 * @as(u64, n);
        if (try bytes.int(u32, self.data, record) != wanted) continue;
        return try bytes.slice(self.data, try bytes.int(u32, self.data, record + 8), try bytes.int(u32, self.data, record + 12));
    }
    return null;
}

pub fn table(self: Directory, comptime tag: *const [4]u8) Error![]const u8 {
    return try find(self, tag) orelse error.InvalidFont;
}
