//! Whether the message files of two languages can be used together, on build (`check`) and on reading (`invalid`).
const std = @import("std");

const lines = @import("i18n/message/entries.zig");
const types = @import("i18n/message/types.zig");

/// Refuses to compile files that differ. Only the compiler reads them: nothing of them goes into the binary.
pub fn check(comptime pt_br: []const u8, comptime en_us: []const u8) void {
    comptime {
        @setEvalBranchQuota(200_000_000);
        if (unbuildable(pt_br, en_us)) |key| @compileError("i18n: pt-BR and en-US differ, or lack, at key " ++ key);
    }
}

/// What `invalid` finds, walking the keys in order: `invalid` allocates its indexes, which the compiler cannot.
fn unbuildable(comptime first: []const u8, comptime second: []const u8) ?[]const u8 {
    comptime {
        const a = lines.pairs(first);
        const b = lines.pairs(second);
        for (0..@max(a.len, b.len)) |at| {
            if (at == a.len) return b[at][0];
            if (at == b.len) return a[at][0];
            if (!std.mem.eql(u8, a[at][0], b[at][0])) return if (lines.before({}, a[at], b[at])) a[at][0] else b[at][0];
            if (at != 0 and std.mem.eql(u8, a[at][0], a[at - 1][0])) return a[at][0];
            if (std.mem.startsWith(u8, a[at][0], "format.")) continue;
            if (!holds(a[at][1], b[at][1]) or !holds(b[at][1], a[at][1])) return a[at][0];
        }
        return lacks(first);
    }
}

/// The first key that makes the two files unusable: see `mismatch` and `lacks`. `a` is only used during the call.
pub fn invalid(a: std.mem.Allocator, first: []const u8, second: []const u8) !?[]const u8 {
    return try mismatch(a, first, second) orelse lacks(first);
}

/// The first of the keys that format that `file` doesn't have.
fn lacks(file: []const u8) ?[]const u8 {
    const format_keys = @import("i18n/format/types.zig").keys;
    for (format_keys) |key| {
        if (lines.lookup(file, key) == null) return key;
    }
    return null;
}

/// The first key that one file has and the other doesn't, that repeats, or whose placeholders differ; those of the
/// `format.*` keys may differ, each language ordering a date its way. `a` is only used during the call.
pub fn mismatch(a: std.mem.Allocator, first: []const u8, second: []const u8) !?[]const u8 {
    var of_first = try index(a, first);
    defer of_first.deinit(a);
    var of_second = try index(a, second);
    defer of_second.deinit(a);
    return uncovered(of_first, of_second) orelse uncovered(of_second, of_first);
}

/// One pass over `file`: searching it for each key takes seconds in debug with a thousand of them.
fn index(a: std.mem.Allocator, file: []const u8) !types.Index {
    var found: types.Index = .empty;
    errdefer found.deinit(a);
    var entries: types.Entries = .init(file);
    while (entries.next()) |entry| {
        const slot = try found.getOrPut(a, entry.key);
        if (slot.found_existing) slot.value_ptr.repeated = true else slot.value_ptr.* = .{ .value = entry.value };
    }
    return found;
}

fn uncovered(of: types.Index, by: types.Index) ?[]const u8 {
    for (of.keys(), of.values()) |key, message| {
        if (message.repeated) return key;
        const other = by.get(key) orelse return key;
        if (!std.mem.startsWith(u8, key, "format.") and !holds(other.value, message.value)) return key;
    }
    return null;
}

/// Whether `template` has every placeholder of `of`.
fn holds(template: []const u8, of: []const u8) bool {
    var rest = of;
    while (std.mem.indexOfScalar(u8, rest, '{')) |open| {
        const close = std.mem.indexOfScalarPos(u8, rest, open, '}') orelse break;
        if (std.mem.indexOf(u8, template, rest[open .. close + 1]) == null) return false;
        rest = rest[close + 1 ..];
    }
    return true;
}
