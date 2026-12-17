//! What makes two names of a bank the same merchant.
const std = @import("std");
const Allocator = std.mem.Allocator;

/// Prefixes of the card machines.
const machines = [_][]const u8{ "IFD", "PAG", "PG", "EC", "MP" };

/// Without accents, in capitals, only the words of two letters or more, without the prefix of the machine.
pub fn nameKey(a: Allocator, name: []const u8) Allocator.Error![]const u8 {
    const texts = @import("commons/text.zig");
    const normalized = try texts.normalize(a, name);
    var result: std.ArrayList(u8) = .empty;
    var words: usize = 0;
    var start: usize = 0;
    for (0..normalized.len + 1) |end| {
        if (end < normalized.len and std.ascii.isUpper(normalized[end])) continue;
        const word = normalized[start..end];
        start = end + 1;
        if (word.len < 2) continue;
        words += 1;
        if (words > 1 or !isMachine(word)) try join(a, &result, word);
    }
    return result.items;
}

fn join(a: Allocator, into: *std.ArrayList(u8), word: []const u8) Allocator.Error!void {
    if (into.items.len > 0) try into.append(a, ' ');
    try into.appendSlice(a, word);
}

fn isMachine(word: []const u8) bool {
    for (machines) |machine| {
        if (std.mem.eql(u8, machine, word)) return true;
    }
    return false;
}
