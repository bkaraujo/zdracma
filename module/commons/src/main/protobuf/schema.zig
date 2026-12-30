// coverage: off
// Runs only at compile time: the coverage probe writes nothing there.

//! The description of a message, read at compile time from the `protobuf` declaration of its struct: one entry per
//! field, a number or a tuple of number and `Encoding`; a union field (a `oneof`) takes a struct of its members.
const std = @import("std");

const wire = @import("protobuf/wire.zig");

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

/// The entry of a field in the `protobuf` declaration, as `field` reads it.
pub const Field = struct { number: u32, encoding: Encoding = .default };

/// What a Zig type is on the wire.
pub const Kind = enum { scalar, bytes, array, message, optional, repeated, oneof };

/// The number and encoding of a field from its entry in the declaration.
pub fn field(comptime spec: anytype) Field {
    const Spec = @TypeOf(spec);
    if (Spec == comptime_int) return .{ .number = spec };
    if (@typeInfo(Spec) != .@"struct" or !@typeInfo(Spec).@"struct".is_tuple or @typeInfo(Spec).@"struct".field_names.len != 2) {
        @compileError("a protobuf field is a number or a tuple of number and encoding, as `.{ 2, .sint }`");
    }
    return .{ .number = spec[0], .encoding = spec[1] };
}

pub fn kindOf(comptime V: type) Kind {
    if (V == []const u8) return .bytes;
    return switch (@typeInfo(V)) {
        .bool, .int, .float, .@"enum" => .scalar,
        .array => |info| if (info.child == u8) .array else @compileError("protobuf has no field for " ++ @typeName(V)),
        .pointer => |info| if (V == []const info.child) .repeated else @compileError("protobuf has no field for " ++ @typeName(V)),
        .@"struct" => .message,
        .optional => .optional,
        .@"union" => .oneof,
        else => @compileError("protobuf has no field for " ++ @typeName(V)),
    };
}

/// How a scalar of type `V` goes on the wire.
pub fn scalarWire(comptime V: type, comptime encoding: Encoding) wire.Wire {
    if (V == f32) return .i32;
    if (V == f64) return .i64;
    if (@typeInfo(V) == .int and encoding == .fixed) return if (@bitSizeOf(V) <= 32) .i32 else .i64;
    return .varint;
}

/// Whether `V` is a signed integer.
pub fn signed(comptime V: type) bool {
    return std.math.minInt(V) < 0;
}

/// The field indexes of `T` in the order of their numbers; a oneof goes at its lowest number.
pub fn order(comptime T: type) [@typeInfo(T).@"struct".field_names.len]usize {
    const names = @typeInfo(T).@"struct".field_names;
    var result: [names.len]usize = undefined;
    for (&result, 0..) |*slot, index| slot.* = index;
    for (1..names.len) |start| {
        var at = start;
        while (at > 0 and lowest(@field(T.protobuf, names[result[at - 1]])) > lowest(@field(T.protobuf, names[result[at]]))) {
            std.mem.swap(usize, &result[at - 1], &result[at]);
            at -= 1;
        }
    }
    return result;
}

fn lowest(comptime spec: anytype) u32 {
    const Spec = @TypeOf(spec);
    if (Spec == comptime_int or @typeInfo(Spec).@"struct".is_tuple) return field(spec).number;
    var result: u32 = wire.max_number;
    for (@typeInfo(Spec).@"struct".field_names) |name| result = @min(result, field(@field(spec, name)).number);
    return result;
}

/// Refuses, at compile time, a `T` that cannot be a message: no `protobuf` declaration, a field without a number or a
/// number without a field, a number repeated or out of range, a type or encoding protobuf does not have.
/// The messages inside `T` are checked when they are written or read.
pub fn check(comptime T: type) void {
    comptime {
        @setEvalBranchQuota(100_000);
        if (@typeInfo(T) != .@"struct" or @typeInfo(T).@"struct".is_tuple) @compileError(@typeName(T) ++ " is not a struct");
        if (!@hasDecl(T, "protobuf")) @compileError(@typeName(T) ++ " has no `protobuf` declaration with its field numbers");
        const info = @typeInfo(T).@"struct";
        const Spec = @TypeOf(T.protobuf);
        for (@typeInfo(Spec).@"struct".field_names) |name| {
            if (!@hasField(T, name)) @compileError(@typeName(T) ++ ".protobuf names `" ++ name ++ "`, which is not a field");
        }
        var numbers: []const u32 = &.{};
        for (info.field_names, info.field_types) |name, Field_| {
            if (!@hasField(Spec, name)) @compileError(@typeName(T) ++ "." ++ name ++ " has no protobuf field number");
            numbers = numbers ++ checkField(Field_, @field(T.protobuf, name), @typeName(T) ++ "." ++ name);
        }
        for (numbers, 0..) |number, index| {
            for (numbers[index + 1 ..]) |other| {
                if (number == other) @compileError(std.fmt.comptimePrint("{s}: field number {d} used twice", .{ @typeName(T), number }));
            }
        }
    }
}

fn checkField(comptime V: type, comptime spec: anytype, comptime where: []const u8) []const u32 {
    const Union = if (@typeInfo(V) == .optional) @typeInfo(V).optional.child else V;
    if (@typeInfo(Union) == .@"union") return checkOneof(Union, spec, where);
    const one = field(spec);
    checkNumber(one.number, where);
    checkType(V, one.encoding, where);
    return &.{one.number};
}

fn checkOneof(comptime U: type, comptime spec: anytype, comptime where: []const u8) []const u32 {
    const Spec = @TypeOf(spec);
    if (Spec == comptime_int or @typeInfo(Spec).@"struct".is_tuple) {
        @compileError(where ++ " is a oneof: give a number to each member, as `.{ .text = 1, .amount = 2 }`");
    }
    for (@typeInfo(Spec).@"struct".field_names) |name| {
        if (!@hasField(U, name)) @compileError(where ++ " names `" ++ name ++ "`, which is not a member");
    }
    var numbers: []const u32 = &.{};
    for (std.enums.values(std.meta.Tag(U))) |member| {
        const name = @tagName(member);
        if (!@hasField(Spec, name)) @compileError(where ++ "." ++ name ++ " has no protobuf field number");
        const Member = @FieldType(U, name);
        const kind = kindOf(Member);
        if (kind == .optional or kind == .repeated or kind == .oneof) {
            @compileError(where ++ "." ++ name ++ ": a oneof member cannot be optional, repeated or a oneof");
        }
        const one = field(@field(spec, name));
        checkNumber(one.number, where ++ "." ++ name);
        checkType(Member, one.encoding, where ++ "." ++ name);
        numbers = numbers ++ .{one.number};
    }
    return numbers;
}

fn checkNumber(comptime number: u32, comptime where: []const u8) void {
    if (number == 0 or number > wire.max_number) @compileError(where ++ ": field numbers go from 1 to 536870911");
    // Reserved by protobuf itself.
    if (number >= 19000 and number <= 19999) @compileError(where ++ ": field numbers 19000 to 19999 are reserved");
}

fn checkType(comptime V: type, comptime encoding: Encoding, comptime where: []const u8) void {
    switch (kindOf(V)) {
        .scalar => checkScalar(V, encoding, where),
        .bytes => if (encoding != .default and encoding != .string) @compileError(where ++ ": text takes only `.string`"),
        .array, .message => if (encoding != .default) @compileError(where ++ ": takes no encoding"),
        .optional => {
            const Child = @typeInfo(V).optional.child;
            if (kindOf(Child) == .optional or kindOf(Child) == .repeated) @compileError(where ++ ": an optional cannot hold that");
            checkType(Child, encoding, where);
        },
        .repeated => {
            const Child = @typeInfo(V).pointer.child;
            const kind = kindOf(Child);
            if (kind == .optional or kind == .repeated or kind == .oneof) @compileError(where ++ ": a repeated field cannot hold that");
            checkType(Child, encoding, where);
        },
        .oneof => @compileError(where ++ ": a oneof is a field of a message"),
    }
}

fn checkScalar(comptime V: type, comptime encoding: Encoding, comptime where: []const u8) void {
    switch (@typeInfo(V)) {
        .int => {
            if (@bitSizeOf(V) > 64) @compileError(where ++ ": integers up to 64 bits");
            if (encoding == .string) @compileError(where ++ ": `.string` is for text");
            if (encoding == .sint and !signed(V)) @compileError(where ++ ": `.sint` is for signed integers");
        },
        .float => {
            if (V != f32 and V != f64) @compileError(where ++ ": floats are `f32` or `f64`");
            if (encoding != .default) @compileError(where ++ ": a float takes no encoding");
        },
        else => {
            if (encoding != .default) @compileError(where ++ ": takes no encoding");
            if (@typeInfo(V) == .@"enum" and std.enums.fromInt(V, 0) == null) {
                @compileError(where ++ ": a proto3 enum needs a value 0, its default");
            }
        },
    }
}
