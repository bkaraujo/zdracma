//! Reading a value as the kind that is expected of it.
const std = @import("std");

const types = @import("pdf/object/types.zig");
const Dict = types.Dict;
const Value = types.Value;

pub fn get(self: Dict, key: []const u8) Value {
    for (self.entries) |entry| {
        if (std.mem.eql(u8, entry.key, key)) return entry.value;
    }
    return .null;
}

pub fn asNumber(self: Value) f64 {
    return switch (self) {
        .number => |number| number,
        else => 0,
    };
}

/// A natural number that fits; zero otherwise.
pub fn asIndex(self: Value) usize {
    const number = self.asNumber();
    return if (number >= 0 and number <= std.math.maxInt(u32)) @intFromFloat(number) else 0;
}

pub fn asName(self: Value) []const u8 {
    return switch (self) {
        .name => |name| name,
        else => "",
    };
}

pub fn asString(self: Value) []const u8 {
    return switch (self) {
        .string => |string| string,
        else => "",
    };
}

pub fn asArray(self: Value) []const Value {
    return switch (self) {
        .array => |array| array,
        else => &.{},
    };
}

/// That of a stream too.
pub fn asDict(self: Value) Dict {
    return switch (self) {
        .dict => |dict| dict,
        .stream => |stream| stream.dict,
        else => .{},
    };
}
