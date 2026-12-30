//! Coercion of a scalar `Value` to a Zig type. A `Policy` says how text is read.

const std = @import("std");
const Allocator = std.mem.Allocator;

const tree = @import("serializer/tree.zig");
const Value = tree.Value;

/// Why a value is not of the type asked; `Document` and the binding of structs return the same.
pub const Error = error{
    OutOfMemory,
    /// Text or a value that is not a number, or does not fit the type.
    InvalidNumber,
    /// A boolean, enum name or scalar that is not what was asked for.
    InvalidValue,
    /// A struct field that is absent and has no default.
    MissingField,
    /// A map where a list was needed, a list where a scalar was, and so on.
    TypeMismatch,
};

/// `wire`: text as it came (JSON, XML). `config`: text is trimmed first (YAML).
pub const Policy = enum {
    wire,
    config,

    fn read(self: Policy, source: []const u8) []const u8 {
        return if (self == .config) std.mem.trim(u8, source, &std.ascii.whitespace) else source;
    }
};

/// A scalar as text; numbers and booleans are written out.
pub fn text(a: Allocator, v: Value, policy: Policy) Error![]const u8 {
    return switch (v) {
        .string => |s| policy.read(s),
        .int => |i| try std.fmt.allocPrint(a, "{d}", .{i}),
        .float => |f| try std.fmt.allocPrint(a, "{d}", .{f}),
        .boolean => |b| if (b) "true" else "false",
        .null, .list, .map => error.TypeMismatch,
    };
}

/// An integer of type `T`: from an integer, a float with no fraction, or text.
pub fn int(comptime T: type, v: Value, policy: Policy) Error!T {
    return switch (v) {
        .int => |i| std.math.cast(T, i) orelse error.InvalidNumber,
        .float => |f| try fromFloat(T, f),
        .string => |s| std.fmt.parseInt(T, policy.read(s), 10) catch error.InvalidNumber,
        else => error.InvalidNumber,
    };
}

fn fromFloat(comptime T: type, f: f64) Error!T {
    if (!std.math.isFinite(f) or f != @trunc(f)) return error.InvalidNumber;
    const wide: i64 = std.math.lossyCast(i64, f);
    return std.math.cast(T, wide) orelse error.InvalidNumber;
}

/// A float of type `T`: from a number or text.
pub fn float(comptime T: type, v: Value, policy: Policy) Error!T {
    return switch (v) {
        .int => |i| @floatFromInt(i),
        .float => |f| @floatCast(f),
        .string => |s| std.fmt.parseFloat(T, policy.read(s)) catch error.InvalidNumber,
        else => error.InvalidNumber,
    };
}

/// A boolean: a boolean, or the text `true` or `false` in any case.
pub fn boolean(v: Value, policy: Policy) Error!bool {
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
