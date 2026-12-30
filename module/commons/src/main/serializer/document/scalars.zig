//! Coercion of a scalar `Value` to a Zig type. A `Policy` says how text is read (`read`).

const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("serializer/document/types.zig");
const Value = @import("serializer/tree/types.zig").Value;

/// `source` as the policy reads it.
pub fn read(self: types.Policy, source: []const u8) []const u8 {
    return if (self == .config) std.mem.trim(u8, source, &std.ascii.whitespace) else source;
}

/// A scalar as text; numbers and booleans are written out.
pub fn text(a: Allocator, v: Value, policy: types.Policy) types.DocumentError![]const u8 {
    return switch (v) {
        .string => |s| policy.read(s),
        .int => |i| try std.fmt.allocPrint(a, "{d}", .{i}),
        .float => |f| try std.fmt.allocPrint(a, "{d}", .{f}),
        .boolean => |b| if (b) "true" else "false",
        .null, .list, .map => error.TypeMismatch,
    };
}

/// An integer of type `T`: from an integer, a float with no fraction, or text.
pub fn int(comptime T: type, v: Value, policy: types.Policy) types.DocumentError!T {
    return switch (v) {
        .int => |i| std.math.cast(T, i) orelse error.InvalidNumber,
        .float => |f| try fromFloat(T, f),
        .string => |s| std.fmt.parseInt(T, policy.read(s), 10) catch error.InvalidNumber,
        else => error.InvalidNumber,
    };
}

fn fromFloat(comptime T: type, f: f64) types.DocumentError!T {
    if (!std.math.isFinite(f) or f != @trunc(f)) return error.InvalidNumber;
    const wide: i64 = std.math.lossyCast(i64, f);
    return std.math.cast(T, wide) orelse error.InvalidNumber;
}

/// A float of type `T`: from a number or text.
pub fn float(comptime T: type, v: Value, policy: types.Policy) types.DocumentError!T {
    return switch (v) {
        .int => |i| @floatFromInt(i),
        .float => |f| @floatCast(f),
        .string => |s| std.fmt.parseFloat(T, policy.read(s)) catch error.InvalidNumber,
        else => error.InvalidNumber,
    };
}

/// A boolean: a boolean, or the text `true` or `false` in any case.
pub fn boolean(v: Value, policy: types.Policy) types.DocumentError!bool {
    switch (v) {
        .boolean => |b| return b,
        .string => |s| {
            const word = policy.read(s);
            if (std.ascii.eqlIgnoreCase(word, "true")) return true;
            if (std.ascii.eqlIgnoreCase(word, "false")) return false;
        },
        else => {},
    }
    return error.InvalidValue;
}
