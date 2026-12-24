//! A deep copy of a value into an arena, for what a job keeps while the frame that built it is gone.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Refusal = @import("domain/shared/refusal.zig").Refusal;

/// `value` with every slice it points to copied into `arena`. Plain data, slices, optionals, arrays, structs and tagged
/// unions; anything else is copied as it is.
pub fn deep(arena: Allocator, value: anytype) Allocator.Error!@TypeOf(value) {
    const T = @TypeOf(value);
    if (T == Refusal) return refusal(arena, value);
    switch (@typeInfo(T)) {
        .pointer => |pointer| {
            if (pointer.size != .slice) @compileError("only slices are copied: " ++ @typeName(T));
            const copy = try arena.alloc(pointer.child, value.len);
            for (copy, value) |*slot, item| slot.* = try deep(arena, item);
            return copy;
        },
        .optional => return if (value) |found| try deep(arena, found) else null,
        .array => {
            var copy: T = undefined;
            for (&copy, value) |*slot, item| slot.* = try deep(arena, item);
            return copy;
        },
        .@"struct" => |info| {
            var copy: T = value;
            inline for (info.field_names) |name| @field(copy, name) = try deep(arena, @field(value, name));
            return copy;
        },
        .@"union" => switch (value) {
            inline else => |payload, tag| return @unionInit(T, @tagName(tag), try deep(arena, payload)),
        },
        .error_union => return try deep(arena, value catch |err| return @as(T, err)),
        else => return value,
    }
}

/// Only the parameters that were given are read: the others are not set.
fn refusal(arena: Allocator, value: Refusal) Allocator.Error!Refusal {
    var copy = value;
    copy.key = try arena.dupe(u8, value.key);
    for (0..value.count) |index| {
        copy.names[index] = try arena.dupe(u8, value.names[index]);
        if (value.params[index] == .text) copy.params[index] = .{ .text = try arena.dupe(u8, value.params[index].text) };
    }
    return copy;
}
