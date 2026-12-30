//! A scalar (bool, integer, enum, float) as the 64 bits written on the wire, and back, checking that it fits its type.
const std = @import("std");

const schema = @import("protobuf/schema.zig");
const Encoding = schema.Encoding;
const wire = @import("protobuf/wire.zig");

/// Why a number read from the wire is not a value of the field.
pub const Error = error{
    /// The number does not fit the Zig type of the field.
    OutOfRange,
    /// An enum value the Zig enum does not have.
    InvalidEnum,
};

/// What `value` puts on the wire: the varint, or the bits of the 4 or 8 bytes.
pub fn toBits(comptime T: type, comptime encoding: Encoding, value: T) u64 {
    return switch (@typeInfo(T)) {
        .bool => @intFromBool(value),
        .float => if (T == f32) @as(u32, @bitCast(value)) else @bitCast(value),
        // Like `int32`: a negative value is sign-extended to 10 bytes.
        .@"enum" => @bitCast(@as(i64, @backingInt(value))),
        else => integer(T, encoding, value),
    };
}

fn integer(comptime T: type, comptime encoding: Encoding, value: T) u64 {
    if (comptime !schema.signed(T)) return value;
    const narrow = @bitSizeOf(T) <= 32;
    return switch (encoding) {
        .sint => if (narrow) wire.zigzag32(value) else wire.zigzag64(value),
        .fixed => if (narrow) @as(u32, @bitCast(@as(i32, value))) else @bitCast(@as(i64, value)),
        else => @bitCast(@as(i64, value)),
    };
}

/// The value of `bits` read from the wire.
pub fn fromBits(comptime T: type, comptime encoding: Encoding, bits: u64) Error!T {
    return switch (@typeInfo(T)) {
        .bool => bits != 0,
        .float => if (T == f32) @bitCast(@as(u32, @truncate(bits))) else @bitCast(bits),
        // Like `int32`: the low 32 bits.
        .@"enum" => std.enums.fromInt(T, @as(i32, @bitCast(@as(u32, @truncate(bits))))) orelse error.InvalidEnum,
        else => std.math.cast(T, try wide(T, encoding, bits)) orelse error.OutOfRange,
    };
}

/// `bits` as the integer it encodes, before narrowing to `T`.
fn wide(comptime T: type, comptime encoding: Encoding, bits: u64) Error!i128 {
    if (comptime !schema.signed(T)) return bits;
    const narrow = @bitSizeOf(T) <= 32;
    return switch (encoding) {
        .sint => if (!narrow) wire.unzigzag64(bits) else wire.unzigzag32(std.math.cast(u32, bits) orelse return error.OutOfRange),
        .fixed => if (narrow) @as(i32, @bitCast(@as(u32, @truncate(bits)))) else @as(i64, @bitCast(bits)),
        else => @as(i64, @bitCast(bits)),
    };
}

/// Whether `value` is the default of its type, left out of the message (`+0.0` only, as protobuf does).
pub fn isZero(comptime T: type, value: T) bool {
    return toBits(T, .default, value) == 0;
}

/// Bytes of `bits` on the wire.
pub fn size(comptime kind: wire.Wire, bits: u64) usize {
    return switch (kind) {
        .varint => wire.varintSize(bits),
        .i32 => 4,
        .i64 => 8,
        .len => @compileError("a scalar is not length-delimited"),
    };
}
