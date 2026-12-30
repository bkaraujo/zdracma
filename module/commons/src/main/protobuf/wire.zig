//! The wire format of protobuf: varints, zigzag, tags and the cursor that reads them.
//! A tag is the field number shifted left by 3 bits, with the wire type in the low 3; groups (wire types 3 and 4) are
//! deprecated and refused.
const std = @import("std");
const Writer = std.Io.Writer;

/// How a value is laid on the wire: a varint, 8 little-endian bytes, a length and that many bytes, or 4 bytes.
pub const Wire = enum(u3) { varint = 0, i64 = 1, len = 2, i32 = 5 };

/// The highest field number: 29 bits.
pub const max_number: u32 = (1 << 29) - 1;
/// The longest varint: 64 bits in groups of 7.
pub const max_varint = 10;

/// Why the bytes read are not a value: what `Reader` returns.
pub const Error = error{
    /// The input ends inside a value.
    Truncated,
    /// Not protobuf: a varint longer than 10 bytes, field number 0 or past 29 bits, a group, an unknown wire type.
    Malformed,
};

/// What comes before each value: the number of its field and how the value is laid.
pub const Tag = struct { number: u32, wire: Wire };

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

/// A cursor over the bytes of one message; what it returns borrows them.
pub const Reader = struct {
    rest: []const u8,

    pub fn done(self: Reader) bool {
        return self.rest.len == 0;
    }

    pub fn varint(self: *Reader) Error!u64 {
        var value: u64 = 0;
        for (0..max_varint) |index| {
            if (index == self.rest.len) return error.Truncated;
            const byte = self.rest[index];
            // The 10th byte holds only the 64th bit.
            if (index == max_varint - 1 and byte > 1) return error.Malformed;
            value |= @as(u64, byte & 0x7f) << @intCast(7 * index);
            if (byte < 0x80) {
                self.rest = self.rest[index + 1 ..];
                return value;
            }
        }
        return error.Malformed;
    }

    /// 4 or 8 little-endian bytes, as `u32` or `u64`.
    pub fn fixed(self: *Reader, comptime T: type) Error!T {
        const chunk = try self.take(@sizeOf(T));
        return std.mem.readInt(T, chunk[0..@sizeOf(T)], .little);
    }

    /// A length and that many bytes.
    pub fn bytes(self: *Reader) Error![]const u8 {
        const length = try self.varint();
        if (length > self.rest.len) return error.Truncated;
        return self.take(@intCast(length));
    }

    pub fn tag(self: *Reader) Error!Tag {
        const value = try self.varint();
        const number = value >> 3;
        if (number == 0 or number > max_number) return error.Malformed;
        const wire = std.enums.fromInt(Wire, @as(u3, @truncate(value))) orelse return error.Malformed;
        return .{ .number = @intCast(number), .wire = wire };
    }

    /// Passes over a value of `wire`: what the decoder does with a field it does not know.
    pub fn skip(self: *Reader, wire: Wire) Error!void {
        switch (wire) {
            .varint => _ = try self.varint(),
            .i64 => _ = try self.take(8),
            .len => _ = try self.bytes(),
            .i32 => _ = try self.take(4),
        }
    }

    fn take(self: *Reader, size: usize) Error![]const u8 {
        if (size > self.rest.len) return error.Truncated;
        const result = self.rest[0..size];
        self.rest = self.rest[size..];
        return result;
    }
};
