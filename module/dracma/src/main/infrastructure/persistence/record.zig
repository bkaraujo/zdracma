//! The frame of a record: size `u32`, CRC-32 `u32` of the payload, payload. Little-endian.
const std = @import("std");
const Allocator = std.mem.Allocator;

/// A greater size is garbage.
pub const max = 1 << 20;
/// Bytes of a record before its payload: the size and the CRC-32.
const overhead = 8;

pub fn crc(bytes: []const u8) u32 {
    return std.hash.Crc32.hash(bytes);
}

pub fn frame(w: *std.Io.Writer, payload: []const u8) std.Io.Writer.Error!void {
    try w.writeInt(u32, @intCast(payload.len), .little);
    try w.writeInt(u32, crc(payload), .little);
    try w.writeAll(payload);
}

/// What `scan` found; the payloads point into the bytes scanned.
pub const Scan = struct {
    /// Where the last whole record ends.
    end: usize,
    payloads: []const []const u8,
};

/// The payloads up to the first record cut short or damaged.
pub fn scan(scratch: Allocator, bytes: []const u8) Allocator.Error!Scan {
    var payloads: std.ArrayList([]const u8) = .empty;
    var end: usize = 0;
    while (next(bytes[end..])) |payload| {
        try payloads.append(scratch, payload);
        end += overhead + payload.len;
    }
    return .{ .end = end, .payloads = payloads.items };
}

/// The payload of the record `bytes` starts with, if whole.
fn next(bytes: []const u8) ?[]const u8 {
    if (bytes.len < overhead) return null;
    const size = std.mem.readInt(u32, bytes[0..4], .little);
    if (size == 0 or size > max or size > bytes.len - overhead) return null;
    const payload = bytes[overhead..][0..size];
    return if (crc(payload) == std.mem.readInt(u32, bytes[4..8], .little)) payload else null;
}
