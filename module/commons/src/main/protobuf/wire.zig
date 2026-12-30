//! The wire format of protobuf: varints, zigzag, tags and the reading of them from a `Reader`.
//! A tag is the field number shifted left by 3 bits, with the wire type in the low 3; groups (wire types 3 and 4) are
//! deprecated and refused.
const std = @import("std");
const Writer = std.Io.Writer;

const types = @import("protobuf/types.zig");
const Error = types.WireError;
const Reader = types.Reader;
const Wire = types.Wire;

/// Bytes of `value` as a varint.
pub fn varintSize(value: u64) usize {
    var rest = value;
    var size: usize = 1;
    while (rest >= 0x80) : (rest >>= 7) size += 1;
    return size;
}

pub fn writeVarint(w: *Writer, value: u64) Writer.Error!void {
    var rest = value;
    while (rest >= 0x80) : (rest >>= 7) try w.writeByte(@as(u8, @truncate(rest)) | 0x80);
    try w.writeByte(@intCast(rest));
}

pub fn tagSize(number: u32) usize {
    return varintSize(@as(u64, number) << 3);
}

pub fn writeTag(w: *Writer, number: u32, wire: Wire) Writer.Error!void {
    try writeVarint(w, (@as(u64, number) << 3) | @backingInt(wire));
}

/// `sint32`: small magnitudes, positive or negative, in few bytes (0, -1, 1, -2 → 0, 1, 2, 3).
pub fn zigzag32(value: i32) u32 {
    const bits: u32 = @bitCast(value);
    const sign: u32 = @bitCast(value >> 31);
    return (bits << 1) ^ sign;
}

pub fn unzigzag32(value: u32) i32 {
    return @bitCast((value >> 1) ^ (0 -% (value & 1)));
}

/// `sint64`, as `zigzag32`.
pub fn zigzag64(value: i64) u64 {
    const bits: u64 = @bitCast(value);
    const sign: u64 = @bitCast(value >> 63);
    return (bits << 1) ^ sign;
}

pub fn unzigzag64(value: u64) i64 {
    return @bitCast((value >> 1) ^ (0 -% (value & 1)));
}

/// Whether nothing is left to read.
pub fn done(reader: Reader) bool {
    return reader.rest.len == 0;
}

pub fn readVarint(reader: *Reader) Error!u64 {
    var value: u64 = 0;
    for (0..types.max_varint) |index| {
        if (index == reader.rest.len) return error.Truncated;
        const byte = reader.rest[index];
        // The 10th byte holds only the 64th bit.
        if (index == types.max_varint - 1 and byte > 1) return error.Malformed;
        value |= @as(u64, byte & 0x7f) << @intCast(7 * index);
        if (byte < 0x80) {
            reader.rest = reader.rest[index + 1 ..];
            return value;
        }
    }
    return error.Malformed;
}

/// 4 or 8 little-endian bytes, as `u32` or `u64`.
pub fn readFixed(reader: *Reader, comptime T: type) Error!T {
    const chunk = try take(reader, @sizeOf(T));
    return std.mem.readInt(T, chunk[0..@sizeOf(T)], .little);
}

/// A length and that many bytes.
pub fn readBytes(reader: *Reader) Error![]const u8 {
    const length = try readVarint(reader);
    if (length > reader.rest.len) return error.Truncated;
    return take(reader, @intCast(length));
}

pub fn readTag(reader: *Reader) Error!types.Tag {
    const value = try readVarint(reader);
    const number = value >> 3;
    if (number == 0 or number > types.max_number) return error.Malformed;
    const wire = std.enums.fromInt(Wire, @as(u3, @truncate(value))) orelse return error.Malformed;
    return .{ .number = @intCast(number), .wire = wire };
}

/// Passes over a value of `wire`: what the decoder does with a field it does not know.
pub fn skip(reader: *Reader, wire: Wire) Error!void {
    switch (wire) {
        .varint => _ = try readVarint(reader),
        .i64 => _ = try take(reader, 8),
        .len => _ = try readBytes(reader),
        .i32 => _ = try take(reader, 4),
    }
}

fn take(reader: *Reader, size: usize) Error![]const u8 {
    if (size > reader.rest.len) return error.Truncated;
    const result = reader.rest[0..size];
    reader.rest = reader.rest[size..];
    return result;
}
