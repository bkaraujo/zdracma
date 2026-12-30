//! The functions of `Value`.
const std = @import("std");

const Scalar = @import("serializer/event/types.zig").Scalar;
const types = @import("serializer/tree/types.zig");

pub fn of(scalar: Scalar) types.Value {
    return switch (scalar) {
        .null => .null,
        .boolean => |b| .{ .boolean = b },
        .int => |i| .{ .int = i },
        .float => |f| .{ .float = f },
        .string => |s| .{ .string = s },
    };
}

/// The value of `key` in a map, or null.
pub fn get(self: types.Value, name: []const u8) ?types.Value {
    const entries = switch (self) {
        .map => |m| m,
        else => return null,
    };
    for (entries) |entry| {
        if (std.mem.eql(u8, entry.key, name)) return entry.value;
    }
    return null;
}
