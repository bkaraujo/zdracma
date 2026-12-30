//! Writing a message, with no allocation: fields in the order of their numbers, the defaults of fields without presence
//! left out (0, false, empty text, empty list), and the length of a nested message computed before it is written.
//! The same value always gives the same bytes. The sizes of nested messages are computed again at each level, so the
//! cost grows with the depth.
const std = @import("std");
const Writer = std.Io.Writer;

const scalar = @import("protobuf/scalar.zig");
const schema = @import("protobuf/schema.zig");
const Field = schema.Field;
const wire = @import("protobuf/wire.zig");

/// Why a message can't be written.
pub const Error = Writer.Error || error{
    /// A `.string` field that is not UTF-8.
    InvalidUtf8,
};

/// Writes `message`, a struct with a `protobuf` declaration.
pub fn write(w: *Writer, message: anytype) Error!void {
    const T = @TypeOf(message);
    comptime schema.check(T);
    const info = @typeInfo(T).@"struct";
    inline for (comptime schema.order(T)) |index| {
        const name = info.field_names[index];
        try writeField(w, info.field_types[index], @field(T.protobuf, name), @field(message, name));
    }
}

/// Bytes `write` puts out for `message`.
pub fn size(message: anytype) usize {
    const T = @TypeOf(message);
    comptime schema.check(T);
    const info = @typeInfo(T).@"struct";
    var total: usize = 0;
    inline for (info.field_names, info.field_types) |name, V| total += fieldSize(V, @field(T.protobuf, name), @field(message, name));
    return total;
}

fn writeField(w: *Writer, comptime V: type, comptime spec: anytype, value: V) Error!void {
    switch (comptime schema.kindOf(V)) {
        .scalar => if (!scalar.isZero(V, value)) try writeOne(w, V, comptime schema.field(spec), value),
        .bytes => if (value.len != 0) try writeOne(w, V, comptime schema.field(spec), value),
        .array, .message => try writeOne(w, V, comptime schema.field(spec), value),
        .optional => if (value) |present| try writePresent(w, @typeInfo(V).optional.child, spec, present),
        .repeated => try writeRepeated(w, @typeInfo(V).pointer.child, comptime schema.field(spec), value),
        .oneof => try writeOneof(w, V, spec, value),
    }
}

fn fieldSize(comptime V: type, comptime spec: anytype, value: V) usize {
    return switch (comptime schema.kindOf(V)) {
        .scalar => if (scalar.isZero(V, value)) 0 else oneSize(V, comptime schema.field(spec), value),
        .bytes => if (value.len == 0) 0 else oneSize(V, comptime schema.field(spec), value),
        .array, .message => oneSize(V, comptime schema.field(spec), value),
        .optional => if (value) |present| presentSize(@typeInfo(V).optional.child, spec, present) else 0,
        .repeated => repeatedSize(@typeInfo(V).pointer.child, comptime schema.field(spec), value),
        .oneof => oneofSize(V, spec, value),
    };
}

/// An optional that is set: written even when it is the default.
fn writePresent(w: *Writer, comptime V: type, comptime spec: anytype, value: V) Error!void {
    if (comptime schema.kindOf(V) == .oneof) return writeOneof(w, V, spec, value);
    try writeOne(w, V, comptime schema.field(spec), value);
}

fn presentSize(comptime V: type, comptime spec: anytype, value: V) usize {
    if (comptime schema.kindOf(V) == .oneof) return oneofSize(V, spec, value);
    return oneSize(V, comptime schema.field(spec), value);
}

/// The member that is set, under its own number.
fn writeOneof(w: *Writer, comptime U: type, comptime spec: anytype, value: U) Error!void {
    switch (value) {
        inline else => |member, tag| {
            const Member = @FieldType(U, @tagName(tag));
            try writeOne(w, Member, comptime schema.field(@field(spec, @tagName(tag))), member);
        },
    }
}

fn oneofSize(comptime U: type, comptime spec: anytype, value: U) usize {
    return switch (value) {
        inline else => |member, tag| oneSize(@FieldType(U, @tagName(tag)), comptime schema.field(@field(spec, @tagName(tag))), member),
    };
}

/// Scalars packed in one length-delimited field; text and messages one field each.
fn writeRepeated(w: *Writer, comptime V: type, comptime field: Field, items: []const V) Error!void {
    if (items.len == 0) return;
    if (comptime schema.kindOf(V) != .scalar) {
        for (items) |item| try writeOne(w, V, field, item);
        return;
    }
    const kind = comptime schema.scalarWire(V, field.encoding);
    try wire.writeTag(w, field.number, .len);
    try wire.writeVarint(w, packedSize(V, field, items));
    for (items) |item| try writeBits(w, kind, scalar.toBits(V, field.encoding, item));
}

fn repeatedSize(comptime V: type, comptime field: Field, items: []const V) usize {
    if (items.len == 0) return 0;
    if (comptime schema.kindOf(V) != .scalar) {
        var total: usize = 0;
        for (items) |item| total += oneSize(V, field, item);
        return total;
    }
    const content = packedSize(V, field, items);
    return wire.tagSize(field.number) + wire.varintSize(content) + content;
}

fn packedSize(comptime V: type, comptime field: Field, items: []const V) usize {
    const kind = comptime schema.scalarWire(V, field.encoding);
    var total: usize = 0;
    for (items) |item| total += scalar.size(kind, scalar.toBits(V, field.encoding, item));
    return total;
}

/// One field with its tag: a scalar, text or bytes, or a nested message.
fn writeOne(w: *Writer, comptime V: type, comptime field: Field, value: V) Error!void {
    switch (comptime schema.kindOf(V)) {
        .scalar => {
            const kind = comptime schema.scalarWire(V, field.encoding);
            try wire.writeTag(w, field.number, kind);
            try writeBits(w, kind, scalar.toBits(V, field.encoding, value));
        },
        .bytes, .array => {
            const bytes: []const u8 = if (V == []const u8) value else &value;
            if (comptime field.encoding == .string) try checkText(bytes);
            try wire.writeTag(w, field.number, .len);
            try wire.writeVarint(w, bytes.len);
            try w.writeAll(bytes);
        },
        .message => {
            try wire.writeTag(w, field.number, .len);
            try wire.writeVarint(w, size(value));
            try write(w, value);
        },
        else => @compileError("no single field for " ++ @typeName(V)),
    }
}

fn oneSize(comptime V: type, comptime field: Field, value: V) usize {
    const content = switch (comptime schema.kindOf(V)) {
        .scalar => {
            const kind = comptime schema.scalarWire(V, field.encoding);
            return wire.tagSize(field.number) + scalar.size(kind, scalar.toBits(V, field.encoding, value));
        },
        .bytes, .array => value.len,
        .message => size(value),
        else => @compileError("no single field for " ++ @typeName(V)),
    };
    return wire.tagSize(field.number) + wire.varintSize(content) + content;
}

fn writeBits(w: *Writer, comptime kind: wire.Wire, bits: u64) Writer.Error!void {
    switch (kind) {
        .varint => try wire.writeVarint(w, bits),
        .i32 => try w.writeInt(u32, @truncate(bits), .little),
        .i64 => try w.writeInt(u64, bits, .little),
        .len => @compileError("a scalar is not length-delimited"),
    }
}

fn checkText(text: []const u8) error{InvalidUtf8}!void {
    if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidUtf8;
}
