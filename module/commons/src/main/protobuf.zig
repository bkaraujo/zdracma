//! Protocol Buffers (proto3, binary format) over Zig structs, with the std only. A message is a struct that declares
//! the number of each field in `protobuf`; a field's Zig type says what it is on the wire:
//!
//! ```zig
//! const Entry = struct {
//!     id: [16]u8,                        // bytes, exactly 16
//!     amount: i64,                       // int64; `.{ 2, .sint }` is sint64, `.{ 2, .fixed }` sfixed64
//!     note: []const u8,                  // bytes; `.{ 3, .string }` is string (UTF-8)
//!     tags: []const u32 = &.{},          // repeated uint32, packed
//!     due: ?Day = null,                  // optional Day (a message), with presence
//!     kind: union(enum) { cash: Cash, card: Card }, // oneof
//!     pub const protobuf = .{ .id = 1, .amount = .{ 2, .sint }, .note = .{ 3, .string }, .tags = 4, .due = 5,
//!         .kind = .{ .cash = 6, .card = 7 } };
//! };
//! ```
//!
//! Types: `bool`; integers up to 64 bits (varint, or `.sint`/`.fixed`); enums with a value 0 (int32 values); `f32`
//! and `f64`; `[]const u8` and `[N]u8`; structs with `protobuf` (nested messages); `?T` (presence); `[]const T`
//! (repeated); `union(enum)` and `?union(enum)` (oneof, a number per member). A wrong declaration fails the build.
//! Out of this version: `map<>`, groups, extensions, the JSON mapping, generating code from `.proto`.
//!
//! Encoding allocates nothing and gives the same bytes for the same value. Decoding allocates its lists in an arena,
//! borrows text from the input, passes over unknown fields, and fails with an error, never a panic, on hostile input.
//!
//! This file is the public API; the files of `protobuf/` are private, and the build refuses them to `dracma` (`layer`).
const std = @import("std");
const Allocator = std.mem.Allocator;

const encoding = @import("protobuf/encode.zig");
const schema = @import("protobuf/schema.zig");
const types = @import("protobuf/types.zig");
pub const DecodeError = types.DecodeError;
pub const EncodeError = types.EncodeError;
pub const Encoding = types.Encoding;
pub const Field = types.Field;
pub const Kind = types.Kind;
pub const Limits = types.Limits;

/// Writes `message`, a struct with a `protobuf` declaration.
pub fn encode(w: *std.Io.Writer, message: anytype) EncodeError!void {
    return encoding.write(w, message);
}

/// Bytes `encode` writes for `message`.
pub fn encodedSize(message: anytype) usize {
    return encoding.size(message);
}

/// Reads a `T` from `bytes`: lists in `arena`, text and bytes borrowed from `bytes`.
pub fn decode(comptime T: type, arena: Allocator, bytes: []const u8, limits: Limits) DecodeError!T {
    const decoding = @import("protobuf/decode.zig");
    return decoding.read(T, arena, bytes, limits);
}

/// Refuses, at compile time, a `T` that cannot be a message. This function and the ones below describe a message to
/// who writes it in another language.
pub fn check(comptime T: type) void {
    schema.check(T);
}

/// The number and encoding of a field from its entry in the `protobuf` declaration.
pub fn field(comptime spec: anytype) Field {
    return schema.field(spec);
}

/// What `V`, the type of a field, is on the wire.
pub fn kindOf(comptime V: type) Kind {
    return schema.kindOf(V);
}

/// The field indexes of `T` in the order of their numbers; a oneof goes at its lowest number.
pub fn order(comptime T: type) [@typeInfo(T).@"struct".field_names.len]usize {
    return schema.order(T);
}

/// Whether `V` is a signed integer.
pub fn signed(comptime V: type) bool {
    return schema.signed(V);
}
