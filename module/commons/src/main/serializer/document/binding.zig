//! Binding of a `Value` to Zig types: structs by field name (a missing field takes its default, an optional becomes null),
//! slices from lists, optionals, enums by name, text, numbers and booleans, and `Value` itself.

const std = @import("std");
const Allocator = std.mem.Allocator;

const scalars = @import("serializer/document/scalars.zig");
const types = @import("serializer/document/types.zig");
const Value = @import("serializer/tree/types.zig").Value;

/// `v` as a `T`; slices and text are allocated in `a` (an arena).
pub fn bind(comptime T: type, a: Allocator, v: Value, policy: types.Policy) types.DocumentError!T {
    if (T == Value) return v;
    return switch (@typeInfo(T)) {
        .bool => scalars.boolean(v, policy),
        .int => scalars.int(T, v, policy),
        .float => scalars.float(T, v, policy),
        .@"enum" => enumNamed(T, try scalars.text(a, v, policy)),
        .optional => |optional| if (v == .null) null else try bind(optional.child, a, v, policy),
        .pointer => |pointer| try bindSlice(pointer.child, a, v, policy),
        .@"struct" => bindStruct(T, a, v, policy),
        else => @compileError("cannot bind to " ++ @typeName(T)),
    };
}

fn enumNamed(comptime T: type, name: []const u8) types.DocumentError!T {
    return std.meta.stringToEnum(T, name) orelse error.InvalidValue;
}

fn bindSlice(comptime Child: type, a: Allocator, v: Value, policy: types.Policy) types.DocumentError![]const Child {
    if (Child == u8) return scalars.text(a, v, policy);
    const items = switch (v) {
        .list => |list| list,
        else => return error.TypeMismatch,
    };
    const out = try a.alloc(Child, items.len);
    for (items, out) |item, *slot| slot.* = try bind(Child, a, item, policy);
    return out;
}

fn bindStruct(comptime T: type, a: Allocator, v: Value, policy: types.Policy) types.DocumentError!T {
    if (v != .map) return error.TypeMismatch;
    const info = @typeInfo(T).@"struct";
    var out: T = undefined;
    inline for (info.field_names, info.field_types, info.field_attrs) |name, Field, attrs| {
        @field(out, name) = if (v.get(name)) |found|
            try bind(Field, a, found, policy)
        else if (attrs.defaultValue(Field)) |fallback|
            fallback
        else if (@typeInfo(Field) == .optional)
            null
        else
            return error.MissingField;
    }
    return out;
}
