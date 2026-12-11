//! Runs a source of events into a processor; `ValueEmitter` is the source for Zig values.

const std = @import("std");
const events = @import("serializer/processor.zig");
const tree = @import("serializer/tree.zig");

const Allocator = std.mem.Allocator;
const Error = events.Error;
const Processor = events.Processor;
const Value = tree.Value;

/// The document of `emitter` (any type with `emit(self, Processor) Error!void`) as a tree, built in `a` (an arena).
pub fn build(a: Allocator, emitter: anytype, repeated: tree.Repeated) Error!?Value {
    var builder = tree.TreeProcessor.init(a, repeated);
    try emitter.emit(builder.processor());
    return builder.tree();
}

/// Sends a tree to `p`.
pub fn emitTree(p: Processor, value: Value) Error!void {
    switch (value) {
        .null => try p.scalar(.null),
        .boolean => |b| try p.scalar(.{ .boolean = b }),
        .int => |i| try p.scalar(.{ .int = i }),
        .float => |f| try p.scalar(.{ .float = f }),
        .string => |s| try p.scalar(.{ .string = s }),
        .list => |items| {
            try p.startList();
            for (items) |item| try emitTree(p, item);
            try p.endList();
        },
        .map => |entries| {
            try p.startMap();
            for (entries) |entry| {
                try p.key(entry.key);
                try emitTree(p, entry.value);
            }
            try p.endMap();
        },
    }
}

/// Any Zig value as a document: text, numbers, booleans and null are scalars, an enum its name, a struct a map of
/// its fields, a slice, array or tuple a list, a `Value` its tree; an optional is its payload or null.
pub fn emitValue(p: Processor, value: anytype) Error!void {
    const T = @TypeOf(value);
    if (T == Value) return emitTree(p, value);
    switch (@typeInfo(T)) {
        .null => try p.scalar(.null),
        .bool => try p.scalar(.{ .boolean = value }),
        .int, .comptime_int => try p.scalar(.{ .int = @intCast(value) }),
        .float, .comptime_float => try p.scalar(.{ .float = @floatCast(value) }),
        .@"enum" => try p.scalar(.{ .string = @tagName(value) }),
        .optional => if (value) |payload| try emitValue(p, payload) else try p.scalar(.null),
        .pointer => |ptr| try emitPointer(p, value, ptr),
        .array => try emitList(p, &value),
        .@"struct" => try emitStruct(p, value),
        else => @compileError("cannot emit " ++ @typeName(T)),
    }
}

fn emitPointer(p: Processor, value: anytype, comptime ptr: std.builtin.Type.Pointer) Error!void {
    switch (ptr.size) {
        .one => if (comptime isText(ptr.child)) try p.scalar(.{ .string = value }) else try emitValue(p, value.*),
        .slice => if (ptr.child == u8) try p.scalar(.{ .string = value }) else try emitList(p, value),
        else => @compileError("cannot emit " ++ @typeName(@TypeOf(value))),
    }
}

/// A pointer to an array of bytes, as a string literal is.
fn isText(comptime T: type) bool {
    return @typeInfo(T) == .array and @typeInfo(T).array.child == u8;
}

fn emitList(p: Processor, items: anytype) Error!void {
    try p.startList();
    for (items) |item| try emitValue(p, item);
    try p.endList();
}

fn emitStruct(p: Processor, value: anytype) Error!void {
    const info = @typeInfo(@TypeOf(value)).@"struct";
    if (info.is_tuple) {
        try p.startList();
        inline for (info.field_names) |name| try emitValue(p, @field(value, name));
        return p.endList();
    }
    try p.startMap();
    inline for (info.field_names) |name| {
        try p.key(name);
        try emitValue(p, @field(value, name));
    }
    try p.endMap();
}

/// A Zig value as an emitter: `build(a, ValueEmitter(@TypeOf(v)){ .value = v }, .replace)`.
pub fn ValueEmitter(comptime T: type) type {
    return struct {
        value: T,

        pub fn emit(self: @This(), p: Processor) Error!void {
            try emitValue(p, self.value);
        }
    };
}

/// Wraps `value` as an emitter.
pub fn valueOf(value: anytype) ValueEmitter(@TypeOf(value)) {
    return .{ .value = value };
}
