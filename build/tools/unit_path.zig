//! The name the rules of `build.conf` give a file: `<project>/<path from its src/main>`.
const std = @import("std");

/// The project of a directory `module/<project>/src/main`; any other directory is its own project.
/// The build passes the directory as `./module/<project>/src/main`.
pub fn projectOf(given: []const u8) []const u8 {
    const root = if (std.mem.startsWith(u8, given, "./")) given[2..] else given;
    const prefix = "module/";
    if (!std.mem.startsWith(u8, root, prefix)) return root;
    const rest = root[prefix.len..];
    return rest[0 .. std.mem.indexOfScalar(u8, rest, '/') orelse rest.len];
}

/// Whether one of the space separated `names` is `path`, or a directory (ending in `/`) that holds it.
pub fn matches(names: []const u8, path: []const u8) bool {
    var items = std.mem.tokenizeScalar(u8, names, ' ');
    while (items.next()) |name| {
        if (std.mem.eql(u8, name, path)) return true;
        if (std.mem.endsWith(u8, name, "/") and std.mem.startsWith(u8, path, name)) return true;
    }
    return false;
}

/// Whether `files` take `path` in and none of its names starting with `!` leaves it out.
pub fn takes(files: []const u8, path: []const u8) bool {
    var items = std.mem.tokenizeScalar(u8, files, ' ');
    var taken = false;
    while (items.next()) |item| {
        if (item[0] == '!') {
            if (matches(item[1..], path)) return false;
        } else if (matches(item, path)) taken = true;
    }
    return taken;
}

test "names a project by its directory" {
    try std.testing.expectEqualStrings("server", projectOf("module/server/src/main"));
    try std.testing.expectEqualStrings("domain", projectOf("./module/domain/src/main"));
    try std.testing.expectEqualStrings("build/tools", projectOf("build/tools"));
}

test "matches a file or a directory" {
    try std.testing.expect(matches("libs/ sys.zig", "libs/a.zig"));
    try std.testing.expect(matches("libs/ sys.zig", "sys.zig"));
    try std.testing.expect(!matches("libs/", "lib.zig"));
}

test "leaves out the names with an exclamation mark" {
    try std.testing.expect(takes("libs/ !libs/a.zig", "libs/b.zig"));
    try std.testing.expect(!takes("libs/ !libs/a.zig", "libs/a.zig"));
    try std.testing.expect(!takes("!libs/a.zig", "sys.zig"));
}
