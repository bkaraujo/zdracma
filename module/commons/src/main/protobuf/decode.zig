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
const Field = schema.Field;
const wire = @import("protobuf/wire.zig");

/// Why the bytes can't be read as the message asked.
pub const Error = wire.Error || scalar.Error || Allocator.Error || error{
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

/// Reads a `T` from `bytes`; lists go in `arena`, text and bytes borrow `bytes`.
pub fn read(comptime T: type, arena: Allocator, bytes: []const u8, limits: Limits) Error!T {
    comptime schema.check(T);
    if (bytes.len > limits.max_bytes) return error.TooLarge;
    var memory = limits.memory_base +| limits.memory_per_byte *| bytes.len;
    const context: Context = .{ .arena = arena, .max_depth = limits.max_depth, .memory = &memory };
    return context.message(T, bytes);
}

/// What the first pass found of one field.
const Count = struct {
    /// Values of a repeated field; times any other field came.
    items: usize = 0,
    /// Bytes of the parts of a nested message.
    bytes: usize = 0,
};

/// Where the second pass is in one field: the next value of a list, the next byte of the parts of a message.
const Part = struct {
    filled: usize = 0,
    buffer: []u8 = &.{},
};

/// A message being read: the value and, per field, its `Count` and `Part`.
fn Frame(comptime T: type) type {
    const fields = @typeInfo(T).@"struct".field_names.len;
    return struct {
        pub const Message = T;

        result: T = undefined,
        counts: [fields]Count = @splat(.{}),
        parts: [fields]Part = @splat(.{}),
    };
}

/// Where a read is: a copy goes down to each nested message with its `depth`, and all share the same `memory`.
const Context = struct {
    arena: Allocator,
    max_depth: u32,
    depth: u32 = 0,
    /// Bytes that may still be allocated.
    memory: *usize,

    /// Asked before each allocation, of `count` values of `V`.
    fn spend(self: Context, comptime V: type, count: usize) Error!void {
        const size = count *| @sizeOf(V);
        if (size > self.memory.*) return error.TooLarge;
        self.memory.* -= size;
    }

    fn deeper(self: Context) Context {
        var result = self;
        result.depth += 1;
        return result;
    }

    fn message(self: Context, comptime T: type, bytes: []const u8) Error!T {
        comptime schema.check(T);
        if (self.depth > self.max_depth) return error.TooDeep;
        var frame: Frame(T) = .{};
        try countFields(T, bytes, &frame.counts);
        try self.start(&frame);
        var reader: wire.Reader = .{ .rest = bytes };
        while (!reader.done()) {
            const tag = try reader.tag();
            if (!try self.fillField(&frame, tag, &reader)) try reader.skip(tag.wire);
        }
        try self.finish(&frame);
        return frame.result;
    }

    /// Before the second pass: the defaults, the lists at their size, the buffers of messages that come in parts.
    fn start(self: Context, frame: anytype) Error!void {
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
                    try self.spend(Item, count);
                    slot.* = try self.arena.alloc(Item, count);
                },
                .message => {},
                .oneof => if (count == 0) return error.MissingField,
            }
            if (comptime merges(V)) {
                if (count > 1) {
                    try self.spend(u8, frame.counts[index].bytes);
                    frame.parts[index].buffer = try self.arena.alloc(u8, frame.counts[index].bytes);
                }
            }
        }
    }

    /// Fills the field of `tag`, if the message has it.
    fn fillField(self: Context, frame: anytype, tag: wire.Tag, reader: *wire.Reader) Error!bool {
        const T = @TypeOf(frame.*).Message;
        const info = @typeInfo(T).@"struct";
        var known = false;
        inline for (info.field_names, info.field_types, 0..) |name, V, index| {
            if (owns(V, @field(T.protobuf, name), tag.number)) {
                known = true;
                try self.fillOne(frame, index, tag, reader);
            }
        }
        return known;
    }

    fn fillOne(self: Context, frame: anytype, comptime index: usize, tag: wire.Tag, reader: *wire.Reader) Error!void {
        const T = @TypeOf(frame.*).Message;
        const name = @typeInfo(T).@"struct".field_names[index];
        const V = @typeInfo(T).@"struct".field_types[index];
        const spec = @field(T.protobuf, name);
        const slot = &@field(frame.result, name);
        if (comptime merges(V)) return self.gather(frame, index, tag, reader);
        switch (comptime schema.kindOf(V)) {
            .scalar, .bytes, .array => slot.* = try self.one(V, comptime schema.field(spec), tag, reader),
            .optional => {
                const Child = @typeInfo(V).optional.child;
                slot.* = if (comptime schema.kindOf(Child) == .oneof)
                    try self.member(Child, spec, tag, reader)
                else
                    try self.one(Child, comptime schema.field(spec), tag, reader);
            },
            .repeated => try self.element(@typeInfo(V).pointer.child, comptime schema.field(spec), tag, reader, frame, index),
            .oneof => slot.* = try self.member(V, spec, tag, reader),
            .message => @compileError("a message merges"),
        }
    }

    /// One value of a list: a packed run of scalars, or a single value.
    // parameters: 7
    fn element(
        self: Context,
        comptime V: type,
        comptime field: Field,
        tag: wire.Tag,
        reader: *wire.Reader,
        frame: anytype,
        comptime index: usize,
    ) Error!void {
        const T = @TypeOf(frame.*).Message;
        // Allocated by `start` in the arena: the slice is const only in the value handed out.
        const list = @constCast(@field(frame.result, @typeInfo(T).@"struct".field_names[index]));
        const part = &frame.parts[index];
        if ((comptime schema.kindOf(V) == .scalar) and tag.wire == .len) {
            part.filled = try fillPacked(V, field, try reader.bytes(), list, part.filled);
            return;
        }
        const item = try self.one(V, field, tag, reader);
        list[part.filled] = item;
        part.filled += 1;
    }

    /// A nested message: read at once when it came once, else its parts gathered for `finish` to read as one.
    fn gather(self: Context, frame: anytype, comptime index: usize, tag: wire.Tag, reader: *wire.Reader) Error!void {
        const T = @TypeOf(frame.*).Message;
        const name = @typeInfo(T).@"struct".field_names[index];
        const V = @typeInfo(T).@"struct".field_types[index];
        const chunk = try lengthDelimited(tag, reader);
        if (frame.counts[index].items == 1) {
            @field(frame.result, name) = try self.deeper().message(Nested(V), chunk);
            return;
        }
        const part = &frame.parts[index];
        @memcpy(part.buffer[part.filled..][0..chunk.len], chunk);
        part.filled += chunk.len;
    }

    /// After the second pass: the messages that came in parts, and those that did not come.
    fn finish(self: Context, frame: anytype) Error!void {
        const T = @TypeOf(frame.*).Message;
        const info = @typeInfo(T).@"struct";
        inline for (info.field_names, info.field_types, 0..) |name, V, index| {
            if (comptime merges(V)) {
                const count = frame.counts[index].items;
                if (count > 1) {
                    @field(frame.result, name) = try self.deeper().message(Nested(V), frame.parts[index].buffer);
                } else if ((comptime @typeInfo(V) != .optional) and count == 0) {
                    @field(frame.result, name) = try self.deeper().message(V, "");
                }
            }
        }
    }

    /// The member of oneof `U` that `tag` names.
    fn member(self: Context, comptime U: type, comptime spec: anytype, tag: wire.Tag, reader: *wire.Reader) Error!U {
        inline for (@typeInfo(@TypeOf(spec)).@"struct".field_names) |name| {
            const field = comptime schema.field(@field(spec, name));
            if (tag.number == field.number) return @unionInit(U, name, try self.one(@FieldType(U, name), field, tag, reader));
        }
        // `owns` found the member before calling.
        return error.Malformed;
    }

    /// A single value: a scalar, text or bytes, or a nested message.
    fn one(self: Context, comptime V: type, comptime field: Field, tag: wire.Tag, reader: *wire.Reader) Error!V {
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
            .message => return self.deeper().message(V, try lengthDelimited(tag, reader)),
            else => @compileError("no single value for " ++ @typeName(V)),
        }
    }
};

/// The first pass: checks the tags and lengths, and counts per field.
fn countFields(comptime T: type, bytes: []const u8, counts: []Count) Error!void {
    const info = @typeInfo(T).@"struct";
    var reader: wire.Reader = .{ .rest = bytes };
    while (!reader.done()) {
        const tag = try reader.tag();
        var known = false;
        inline for (info.field_names, info.field_types, 0..) |name, V, index| {
            if (owns(V, @field(T.protobuf, name), tag.number)) {
                known = true;
                try countOne(V, @field(T.protobuf, name), tag, &reader, &counts[index]);
            }
        }
        if (!known) try reader.skip(tag.wire);
    }
}

fn countOne(comptime V: type, comptime spec: anytype, tag: wire.Tag, reader: *wire.Reader, count: *Count) Error!void {
    if ((comptime schema.kindOf(V) == .repeated and schema.kindOf(@typeInfo(V).pointer.child) == .scalar) and tag.wire == .len) {
        count.items += try packedCount(@typeInfo(V).pointer.child, comptime schema.field(spec), try reader.bytes());
        return;
    }
    if ((comptime merges(V)) and tag.wire == .len) {
        count.bytes += (try reader.bytes()).len;
        count.items += 1;
        return;
    }
    count.items += 1;
    try reader.skip(tag.wire);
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
    var reader: wire.Reader = .{ .rest = chunk };
    var next = at;
    while (!reader.done()) : (next += 1) {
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

fn lengthDelimited(tag: wire.Tag, reader: *wire.Reader) Error![]const u8 {
    if (tag.wire != .len) return error.WrongType;
    return reader.bytes();
}

fn readBits(reader: *wire.Reader, comptime kind: wire.Wire) Error!u64 {
    return switch (kind) {
        .varint => reader.varint(),
        .i32 => try reader.fixed(u32),
        .i64 => reader.fixed(u64),
        .len => @compileError("a scalar is not length-delimited"),
    };
}

fn checkText(text: []const u8) Error!void {
    if (!std.unicode.utf8ValidateSlice(text)) return error.InvalidUtf8;
}
