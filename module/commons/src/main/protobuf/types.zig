//! The types of `commons::protobuf`, with the constants of the wire format; the functions over them are in the other
//! files of the directory.
const std = @import("std");
const Allocator = std.mem.Allocator;

/// The highest field number: 29 bits.
pub const max_number: u32 = (1 << 29) - 1;
/// The longest varint: 64 bits in groups of 7.
pub const max_varint = 10;

/// How a value is laid on the wire: a varint, 8 little-endian bytes, a length and that many bytes, or 4 bytes.
pub const Wire = enum(u3) { varint = 0, i64 = 1, len = 2, i32 = 5 };

/// What comes before each value: the number of its field and how the value is laid.
pub const Tag = struct { number: u32, wire: Wire };

/// A cursor over the bytes of one message, moved by the `read` functions of `wire.zig`; what they return borrows them.
pub const Reader = struct { rest: []const u8 };

/// How a field differs from the default of its Zig type.
pub const Encoding = enum {
    default,
    /// Zigzag varint (`sint32`, `sint64`): signed integers that are often negative.
    sint,
    /// 4 or 8 bytes (`fixed32`, `fixed64`, `sfixed32`, `sfixed64`): integers that are often large.
    fixed,
    /// Text (`string`): UTF-8, checked both ways; a plain `[]const u8` is `bytes`.
    string,
};

/// The entry of a field in the `protobuf` declaration, as `schema.field` reads it.
pub const Field = struct { number: u32, encoding: Encoding = .default };

/// What a Zig type is on the wire.
pub const Kind = enum { scalar, bytes, array, message, optional, repeated, oneof };

/// Why the bytes read are not a value.
pub const WireError = error{
    /// The input ends inside a value.
    Truncated,
    /// Not protobuf: a varint longer than 10 bytes, field number 0 or past 29 bits, a group, an unknown wire type.
    Malformed,
};

/// Why a number read from the wire is not a value of the field.
pub const ScalarError = error{
    /// The number does not fit the Zig type of the field.
    OutOfRange,
    /// An enum value the Zig enum does not have.
    InvalidEnum,
};

/// Why a message can't be written.
pub const EncodeError = std.Io.Writer.Error || error{
    /// A `.string` field that is not UTF-8.
    InvalidUtf8,
};

/// Why the bytes can't be read as the message asked.
pub const DecodeError = WireError || ScalarError || Allocator.Error || error{
    /// A known field came with a wire type that is not its own.
    WrongType,
    /// A `.string` field that is not UTF-8.
    InvalidUtf8,
    /// A oneof that is not optional came with no member.
    MissingField,
    /// Messages nested deeper than `Limits.max_depth`.
    TooDeep,
    /// More bytes than `Limits.max_bytes`, or more memory than the limits let them take.
    TooLarge,
};

/// Bounds against hostile input. A message with nothing in it takes two bytes in a list, and the whole size of its Zig
/// value in memory: what a read may take is `memory_base` and `memory_per_byte` times its input. A list of real values
/// is far from it.
pub const Limits = struct {
    /// Messages inside messages, the outermost at depth 0.
    max_depth: u32 = 64,
    /// Bytes of the whole input.
    max_bytes: usize = 64 << 20,
    /// Bytes of lists any input may take, however short.
    memory_base: usize = 16 << 20,
    /// Bytes of lists each byte of the input adds to it; a packed run of numbers takes 8.
    memory_per_byte: usize = 10,
};

/// What the first pass of a read found of one field.
pub const Count = struct {
    /// Values of a repeated field; times any other field came.
    items: usize = 0,
    /// Bytes of the parts of a nested message.
    bytes: usize = 0,
};

/// Where the second pass is in one field: the next value of a list, the next byte of the parts of a message.
pub const Part = struct {
    filled: usize = 0,
    buffer: []u8 = &.{},
};

/// A message being read: the value and, per field, its `Count` and `Part`.
pub fn Frame(comptime T: type) type {
    const fields = @typeInfo(T).@"struct".field_names.len;
    return struct {
        pub const Message = T;

        result: T = undefined,
        counts: [fields]Count = @splat(.{}),
        parts: [fields]Part = @splat(.{}),
    };
}

/// Where a read is: a copy goes down to each nested message with its `depth`, and all share the same `memory`.
pub const Context = struct {
    arena: Allocator,
    max_depth: u32,
    depth: u32 = 0,
    /// Bytes that may still be allocated.
    memory: *usize,
};
