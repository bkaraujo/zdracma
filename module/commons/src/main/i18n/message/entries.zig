//! The lines of a message file: one after the other, by key, and all of them sorted at compile time.
const std = @import("std");

const types = @import("i18n/message/types.zig");

pub fn init(file: []const u8) types.Entries {
    return .{ .lines = std.mem.splitScalar(u8, file, '\n') };
}

pub fn next(self: *types.Entries) ?types.Entry {
    while (self.lines.next()) |line| {
        const text = std.mem.trim(u8, line, " \t\r");
        if (std.mem.startsWith(u8, text, "#")) continue;
        const at = std.mem.indexOfScalar(u8, text, '=') orelse continue;
        return .{ .key = text[0..at], .value = text[at + 1 ..] };
    }
    return null;
}

/// The text of `key` in `file`; a key without one is its own.
pub fn term(file: []const u8, key: []const u8) []const u8 {
    return lookup(file, key) orelse key;
}

/// The text of `key` in `file`, or null.
pub fn lookup(file: []const u8, key: []const u8) ?[]const u8 {
    var entries: types.Entries = .init(file);
    while (entries.next()) |entry| {
        if (std.mem.eql(u8, entry.key, key)) return entry.value;
    }
    return null;
}

/// The `key=value` pairs of `file`, in the order of the keys (the repeated ones side by side), at compile time.
pub fn pairs(comptime file: []const u8) []const types.Pair {
    comptime {
        @setEvalBranchQuota(200_000_000);
        var total: usize = 0;
        var counting: types.Entries = .init(file);
        while (counting.next()) |_| total += 1;
        var out: [total]types.Pair = undefined;
        var entries: types.Entries = .init(file);
        var at: usize = 0;
        while (entries.next()) |entry| : (at += 1) out[at] = .{ entry.key, entry.value };
        std.mem.sortUnstable(types.Pair, &out, {}, before);
        const sorted = out;
        return &sorted;
    }
}

/// Whether the key of `a` comes before the one of `b`.
pub fn before(_: void, a: types.Pair, b: types.Pair) bool {
    return std.mem.lessThan(u8, a[0], b[0]);
}
