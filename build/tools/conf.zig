//! Reads `build.conf`, one `key = value` per line, for the checks of this directory.
const std = @import("std");

/// The number set for `key` in the file `path`; ends the check with a message when there is none.
pub fn number(io: std.Io, arena: std.mem.Allocator, path: []const u8, key: []const u8) !u32 {
    const text = try std.Io.Dir.cwd().readFileAlloc(io, path, arena, .unlimited);
    return find(text, key) catch |err| std.process.fatal("{s}: '{s}': {t}", .{ path, key, err });
}

/// The texts set for `key` in the file `path`, one for each line that has it.
pub fn texts(io: std.Io, arena: std.mem.Allocator, path: []const u8, key: []const u8) ![]const []const u8 {
    return all(arena, try std.Io.Dir.cwd().readFileAlloc(io, path, arena, .unlimited), key);
}

fn all(arena: std.mem.Allocator, text: []const u8, key: []const u8) ![]const []const u8 {
    var result: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var parts = std.mem.splitScalar(u8, line, '=');
        if (!std.mem.eql(u8, std.mem.trim(u8, parts.first(), " \t\r"), key)) continue;
        try result.append(arena, std.mem.trim(u8, parts.rest(), " \t\r"));
    }
    return result.items;
}

fn find(text: []const u8, key: []const u8) !u32 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var parts = std.mem.splitScalar(u8, line, '=');
        if (!std.mem.eql(u8, std.mem.trim(u8, parts.first(), " \t\r"), key)) continue;
        return std.fmt.parseInt(u32, std.mem.trim(u8, parts.rest(), " \t\r"), 10);
    }
    return error.MissingKey;
}

test "finds the number of a key, apart from the comments" {
    const text = "# a = 1\r\nab = 2\na = 3\r\n";
    try std.testing.expectEqual(3, try find(text, "a"));
    try std.testing.expectError(error.MissingKey, find(text, "b"));
}

test "finds every text of a repeated key" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try all(arena.allocator(), "# a = 0\na = x: y\r\nb = 1\na = z\n", "a");
    try std.testing.expectEqual(2, found.len);
    try std.testing.expectEqualStrings("x: y", found[0]);
    try std.testing.expectEqualStrings("z", found[1]);
}
