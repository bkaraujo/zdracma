//! Big-endian reads that check their bounds: a font that lies about its sizes is an error, never a read outside it.
const std = @import("std");

/// `InvalidFont`: malformed or cut short; `UnsupportedFont`: of a kind these readers do not take.
pub const Error = error{ InvalidFont, UnsupportedFont };

/// The `len` bytes of `data` from `offset`.
pub fn slice(data: []const u8, offset: u64, len: u64) Error![]const u8 {
    if (offset + len > data.len) return error.InvalidFont;
    return data[@intCast(offset)..][0..@intCast(len)];
}

pub fn int(comptime T: type, data: []const u8, offset: u64) Error!T {
    const bytes = try slice(data, offset, @sizeOf(T));
    return std.mem.readInt(T, bytes[0..@sizeOf(T)], .big);
}
