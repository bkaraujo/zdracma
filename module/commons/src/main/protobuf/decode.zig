//! Reading a message in two passes over its bytes. The first checks the framing, counts the values of each repeated
//! field and adds up the parts of a nested message that comes more than once; the second fills the values. Each list
//! is allocated once, at its size, in the arena; text and bytes borrow the input. A nested message that comes more
//! than once is merged, as protobuf says, by reading its parts as one; a oneof keeps the last member that came.
//! A field the message does not know is passed over. A field missing from the input takes the protobuf default: 0,
//! false, empty text, an empty list, null for an optional, a nested message read from no bytes.
const std = @import("std");
const Allocator = std.mem.Allocator;

const scalar = @import("protobuf/scalar.zig");
const schema = @import("protobuf/schema.zig");
const types = @import("protobuf/types.zig");
const Context = types.Context;
const Count = types.Count;
const Error = types.DecodeError;
const Field = types.Field;
const Reader = types.Reader;
const Tag = types.Tag;
const wire = @import("protobuf/wire.zig");

/// Reads a `T` from `bytes`; lists go in `arena`, text and bytes borrow `bytes`.
pub fn read(comptime T: type, arena: Allocator, bytes: []const u8, limits: types.Limits) Error!T {
    comptime schema.check(T);
    if (bytes.len > limits.max_bytes) return error.TooLarge;
    var memory = limits.memory_base +| limits.memory_per_byte *| bytes.len;
    return readMessage(.{ .arena = arena, .max_depth = limits.max_depth, .memory = &memory }, T, bytes);
}

/// Asked before each allocation, of `count` values of `V`.
fn spend(context: Context, comptime V: type, count: usize) Error!void {
    const size = count *| @sizeOf(V);
    if (size > context.memory.*) return error.TooLarge;
    context.memory.* -= size;
}

fn deeper(context: Context) Context {
    var result = context;
    result.depth += 1;
    return result;
}

fn readMessage(context: Context, comptime T: type, bytes: []const u8) Error!T {
    comptime schema.check(T);
    if (context.depth > context.max_depth) return error.TooDeep;
    var frame: types.Frame(T) = .{};
    try countFields(T, bytes, &frame.counts);
    try start(context, &frame);
    var reader: Reader = .{ .rest = bytes };
    while (!wire.done(reader)) {
        const tag = try wire.readTag(&reader);
        if (!try fillField(context, &frame, tag, &reader)) try wire.skip(&reader, tag.wire);
    }
    try finish(context, &frame);
    return frame.result;
}

/// Before the second pass: the defaults, the lists at their size, the buffers of messages that come in parts.
fn start(context: Context, frame: anytype) Error!void {
    const T = @TypeOf(frame.*).Message;
    const info = @typeInfo(T).@"struct";
    inline for (info.field_names, info.field_types, 0..) |name, V, index| {
        const slot = &@field(frame.result, name);
        const count = frame.counts[index].items;
        switch (comptime schema.kindOf(V)) {
            .scalar, .bytes, .array => slot.* = zero(V),
            .optional => slot.* = null,
            .repeated => {
                const Item = @typeInfo(V).pointer.child;
                try spend(context, Item, count);
                slot.* = try context.arena.alloc(Item, count);
            },
            .message => {},
            .oneof => if (count == 0) return error.MissingField,
        }
        if (comptime merges(V)) {
            if (count > 1) {
                try spend(context, u8, frame.counts[index].bytes);
                frame.parts[index].buffer = try context.arena.alloc(u8, frame.counts[index].bytes);
            }
        }
    }
}

/// Fills the field of `tag`, if the message has it.
fn fillField(context: Context, frame: anytype, tag: Tag, reader: *Reader) Error!bool {
    const T = @TypeOf(frame.*).Message;
    const info = @typeInfo(T).@"struct";
    var known = false;
    inline for (info.field_names, info.field_types, 0..) |name, V, index| {
        if (owns(V, @field(T.protobuf, name), tag.number)) {
            known = true;
            try fillOne(context, frame, index, tag, reader);
        }
    }
    return known;
}

fn fillOne(context: Context, frame: anytype, comptime index: usize, tag: Tag, reader: *Reader) Error!void {
    const T = @TypeOf(frame.*).Message;
    const name = @typeInfo(T).@"struct".field_names[index];
    const V = @typeInfo(T).@"struct".field_types[index];
    const spec = @field(T.protobuf, name);
    const slot = &@field(frame.result, name);
    if (comptime merges(V)) return gather(context, frame, index, tag, reader);
    switch (comptime schema.kindOf(V)) {
        .scalar, .bytes, .array => slot.* = try readOne(context, V, comptime schema.field(spec), tag, reader),
        .optional => {
            const Child = @typeInfo(V).optional.child;
            slot.* = if (comptime schema.kindOf(Child) == .oneof)
                try readMember(context, Child, spec, tag, reader)
            else
                try readOne(context, Child, comptime schema.field(spec), tag, reader);
        },
        .repeated => try readElement(context, @typeInfo(V).pointer.child, comptime schema.field(spec), tag, reader, frame, index),
        .oneof => slot.* = try readMember(context, V, spec, tag, reader),
        .message => @compileError("a message merges"),
    }
}

/// One value of a list: a packed run of scalars, or a single value.
// parameters: 7
fn readElement(
    context: Context,
    comptime V: type,
    comptime field: Field,
    tag: Tag,
    reader: *Reader,
    frame: anytype,
    comptime index: usize,
) Error!void {
    const T = @TypeOf(frame.*).Message;
    // Allocated by `start` in the arena: the slice is const only in the value handed out.
    const list = @constCast(@field(frame.result, @typeInfo(T).@"struct".field_names[index]));
    const part = &frame.parts[index];
    if ((comptime schema.kindOf(V) == .scalar) and tag.wire == .len) {
        part.filled = try fillPacked(V, field, try wire.readBytes(reader), list, part.filled);
        return;
    }
    const item = try readOne(context, V, field, tag, reader);
    list[part.filled] = item;
    part.filled += 1;
}

/// A nested message: read at once when it came once, else its parts gathered for `finish` to read as one.
fn gather(context: Context, frame: anytype, comptime index: usize, tag: Tag, reader: *Reader) Error!void {
    const T = @TypeOf(frame.*).Message;
    const name = @typeInfo(T).@"struct".field_names[index];
    const V = @typeInfo(T).@"struct".field_types[index];
    const chunk = try lengthDelimited(tag, reader);
    if (frame.counts[index].items == 1) {
        @field(frame.result, name) = try readMessage(deeper(context), Nested(V), chunk);
        return;
    }
    const part = &frame.parts[index];
    @memcpy(part.buffer[part.filled..][0..chunk.len], chunk);
    part.filled += chunk.len;
}

/// After the second pass: the messages that came in parts, and those that did not come.
fn finish(context: Context, frame: anytype) Error!void {
    const T = @TypeOf(frame.*).Message;
    const info = @typeInfo(T).@"struct";
    inline for (info.field_names, info.field_types, 0..) |name, V, index| {
        if (comptime merges(V)) {
            const count = frame.counts[index].items;
            if (count > 1) {
                @field(frame.result, name) = try readMessage(deeper(context), Nested(V), frame.parts[index].buffer);
            } else if ((comptime @typeInfo(V) != .optional) and count == 0) {
                @field(frame.result, name) = try readMessage(deeper(context), V, "");
            }
        }
    }
}

/// The member of oneof `U` that `tag` names.
fn readMember(context: Context, comptime U: type, comptime spec: anytype, tag: Tag, reader: *Reader) Error!U {
    inline for (@typeInfo(@TypeOf(spec)).@"struct".field_names) |name| {
        const field = comptime schema.field(@field(spec, name));
        if (tag.number == field.number) return @unionInit(U, name, try readOne(context, @FieldType(U, name), field, tag, reader));
    }
    // `owns` found the member before calling.
    return error.Malformed;
}

/// A single value: a scalar, text or bytes, or a nested message.
fn readOne(context: Context, comptime V: type, comptime field: Field, tag: Tag, reader: *Reader) Error!V {
    switch (comptime schema.kindOf(V)) {
        .scalar => {
            const kind = comptime schema.scalarWire(V, field.encoding);
            if (tag.wire != kind) return error.WrongType;
            return scalar.fromBits(V, field.encoding, try readBits(reader, kind));
        },
        .bytes => {
            const bytes = try lengthDelimited(tag, reader);
            if (comptime field.encoding == .string) try checkText(bytes);
            return bytes;
        },
        .array => {
            const bytes = try lengthDelimited(tag, reader);
            const length = @typeInfo(V).array.len;
            if (bytes.len != length) return error.Malformed;
            return bytes[0..length].*;
        },
        .message => return readMessage(deeper(context), V, try lengthDelimited(tag, reader)),
        else => @compileError("no single value for " ++ @typeName(V)),
    }
}

/// The first pass: checks the tags and lengths, and counts per field.
fn countFields(comptime T: type, bytes: []const u8, counts: []Count) Error!void {
    const info = @typeInfo(T).@"struct";
    var reader: Reader = .{ .rest = bytes };
    while (!wire.done(reader)) {
        const tag = try wire.readTag(&reader);
        var known = false;
        inline for (info.field_names, info.field_types, 0..) |name, V, index| {
            if (owns(V, @field(T.protobuf, name), tag.number)) {
                known = true;
                try countOne(V, @field(T.protobuf, name), tag, &reader, &counts[index]);
            }
        }
        if (!known) try wire.skip(&reader, tag.wire);
    }
}

fn countOne(comptime V: type, comptime spec: anytype, tag: Tag, reader: *Reader, count: *Count) Error!void {
    if ((comptime schema.kindOf(V) == .repeated and schema.kindOf(@typeInfo(V).pointer.child) == .scalar) and tag.wire == .len) {
        count.items += try packedCount(@typeInfo(V).pointer.child, comptime schema.field(spec), try wire.readBytes(reader));
        return;
    }
    if ((comptime merges(V)) and tag.wire == .len) {
        count.bytes += (try wire.readBytes(reader)).len;
        count.items += 1;
        return;
    }
    count.items += 1;
    try wire.skip(reader, tag.wire);
}

/// Values in a packed run: one per byte that ends a varint, or the length over the width of fixed values.
fn packedCount(comptime V: type, comptime field: Field, chunk: []const u8) Error!usize {
    const kind = comptime schema.scalarWire(V, field.encoding);
    if (comptime kind == .varint) {
        var result: usize = 0;
        for (chunk) |byte| result += @intFromBool(byte < 0x80);
        return result;
    }
    const width = comptime scalar.size(kind, 0);
    if (chunk.len % width != 0) return error.Malformed;
    return chunk.len / width;
}

/// Reads the scalars of a packed run into `list` from `at`; the next free index.
fn fillPacked(comptime V: type, comptime field: Field, chunk: []const u8, list: []V, at: usize) Error!usize {
    const kind = comptime schema.scalarWire(V, field.encoding);
    var reader: Reader = .{ .rest = chunk };
    var next = at;
    while (!wire.done(reader)) : (next += 1) {
        const item = try scalar.fromBits(V, field.encoding, try readBits(&reader, kind));
        list[next] = item;
    }
    return next;
}

/// Whether `tag` names field `V` of entry `spec`, or one of its members if it is a oneof.
fn owns(comptime V: type, comptime spec: anytype, number: u32) bool {
    const Inner = if (@typeInfo(V) == .optional) @typeInfo(V).optional.child else V;
    if (comptime @typeInfo(Inner) != .@"union") return number == comptime schema.field(spec).number;
    inline for (@typeInfo(@TypeOf(spec)).@"struct".field_names) |name| {
        if (number == comptime schema.field(@field(spec, name)).number) return true;
    }
    return false;
}

/// Whether `V` is a nested message, optional or not: one that merges when it comes more than once.
fn merges(comptime V: type) bool {
    return schema.kindOf(V) == .message or (schema.kindOf(V) == .optional and schema.kindOf(@typeInfo(V).optional.child) == .message);
}

/// The message type of a field that merges.
fn Nested(comptime V: type) type {
    return if (@typeInfo(V) == .optional) @typeInfo(V).optional.child else V;
}

fn zero(comptime V: type) V {
    return switch (comptime schema.kindOf(V)) {
        .bytes => "",
        .array => @splat(0),
        else => comptime (scalar.fromBits(V, .default, 0) catch @compileError("no default for " ++ @typeName(V))),
    };
}

fn lengthDelimited(tag: Tag, reader: *Reader) Error![]const u8 {
    if (tag.wire != .len) return error.WrongType;
    return wire.readBytes(reader);
}

fn readBits(reader: *Reader, comptime kind: types.Wire) Error!u64 {
    return switch (kind) {
        .varint => wire.readVarint(reader),
        .i32 => try wire.readFixed(reader, u32),
        .i64 => wire.readFixed(reader, u64),
        .len => @compileError("a scalar is not length-delimited"),
    };
}

fn checkText(text: []const u8) Error!void {
    if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidUtf8;
}
