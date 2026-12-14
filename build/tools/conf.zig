//! Reads `build.conf`, one `key = value` per line, for the checks of this directory.
//! `module/<project>/src/build/build.conf`, when there is one, overrides for that project the keys it sets.
const std = @import("std");

/// The file of `name` next to the `src/main` of a project.
const own_file = "build/build.conf";

/// The settings of a source directory: the general file and, over it, the one of its project.
pub const Conf = struct {
    general: []const u8,
    general_text: []const u8,
    own: []const u8 = "",
    own_text: []const u8 = "",

    /// The number set for `key`; ends the check with a message when there is none.
    pub fn number(self: Conf, key: []const u8) u32 {
        return find(self.textOf(key), key) catch |err| std.process.fatal("{s}: '{s}': {t}", .{ self.file(key), key, err });
    }

    /// The texts set for `key`, one for each line that has it. The lines of the project replace all the general ones.
    pub fn texts(self: Conf, arena: std.mem.Allocator, key: []const u8) ![]const []const u8 {
        return all(arena, self.textOf(key), key);
    }

    /// The file that sets `key`.
    pub fn file(self: Conf, key: []const u8) []const u8 {
        return if (has(self.own_text, key)) self.own else self.general;
    }

    fn textOf(self: Conf, key: []const u8) []const u8 {
        return if (has(self.own_text, key)) self.own_text else self.general_text;
    }
};

/// The settings for the sources of `root`: the file `general` and, when `root` is `<project>/src/main`, the one of
/// `<project>/src/build`, if it exists.
pub fn load(io: std.Io, arena: std.mem.Allocator, general: []const u8, root: []const u8) !Conf {
    const cwd = std.Io.Dir.cwd();
    var result: Conf = .{ .general = general, .general_text = try cwd.readFileAlloc(io, general, arena, .unlimited) };
    const own = try ownPath(arena, root) orelse return result;
    result.own_text = cwd.readFileAlloc(io, own, arena, .unlimited) catch |err| switch (err) {
        error.FileNotFound => return result,
        else => return err,
    };
    result.own = own;
    return result;
}

fn ownPath(arena: std.mem.Allocator, root: []const u8) !?[]const u8 {
    if (!std.mem.eql(u8, std.fs.path.basename(root), "main")) return null;
    const source_dir = std.fs.path.dirname(root) orelse return null;
    return try std.fs.path.join(arena, &.{ source_dir, own_file });
}

fn has(text: []const u8, key: []const u8) bool {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var parts = std.mem.splitScalar(u8, line, '=');
        if (std.mem.eql(u8, std.mem.trim(u8, parts.first(), " \t\r"), key)) return true;
    }
    return false;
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

test "takes a key from the file of the project, or else from the general one" {
    const conf: Conf = .{ .general = "g", .general_text = "a = 1\nb = 2\nl = x\nl = y\n", .own = "o", .own_text = "# b = 9\na = 3\nl = z\n" };
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqual(3, conf.number("a"));
    try std.testing.expectEqual(2, conf.number("b"));
    try std.testing.expectEqualStrings("o", conf.file("a"));
    try std.testing.expectEqualStrings("g", conf.file("b"));
    const lines = try conf.texts(arena.allocator(), "l");
    try std.testing.expectEqual(1, lines.len);
    try std.testing.expectEqualStrings("z", lines[0]);
}

test "looks for the file of a project only from its src/main" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = (try ownPath(arena.allocator(), "module/server/src/main")).?;
    try std.testing.expectEqualStrings("module/server/src/build/build.conf", found);
    try std.testing.expectEqual(null, try ownPath(arena.allocator(), "build/tools"));
}
