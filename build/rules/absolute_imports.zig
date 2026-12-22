//! Build rule: fails when a file imports another by a relative path.
//! Run by `build.of_architecture.zig`, which also gives it the directories of the build itself.
//! Every `.zig` import is the path of a file from the `src/main` of its project (`lang/json.zig`), or from the
//! `src/main` of a library as `<library>/<path>` (`commons`): the same name from any file.
//! In `build/module`, `build/rules` and `build/tools`
//! it is the path from the root of the project (`build/tools/source.zig`). `./` and `../` don't resolve, and
//! neither does a name that is not a file there, such as `json.zig` imported from `lang/xml.zig`.
//! There is no comment that allows an exception.
const std = @import("std");

const conf = @import("build/tools/conf.zig");
const group = @import("build/tools/group.zig");

/// The build directories are checked only by this rule.
pub const reads_build = true;

pub const Context = void;

pub fn read(_: std.mem.Allocator, _: conf.Conf) !void {}

pub fn check(unit: *group.Unit, _: void) !usize {
    return report(unit.arena, unit, unit.io);
}

fn report(arena: std.mem.Allocator, file: *group.Unit, io: std.Io) !usize {
    const tree = (try file.parsed()).tree;
    if (tree.errors.len != 0) return 0;

    const source = @import("build/tools/source.zig");
    const imports = try source.imports(arena, &tree);
    var failures: usize = 0;
    for (imports.keys(), imports.values()) |name, line| {
        if (!std.mem.endsWith(u8, name, ".zig")) continue;
        if (try resolves(arena, io, file.root, name)) continue;
        failures += 1;
        const from = if (isBuild(file.root)) "the root of the project" else file.root;
        std.debug.print("{s}/{s}:{d}: error: import '{s}' must be a path from {s}\n", .{ file.root, file.path, line, name, from });
    }
    return failures;
}

fn resolves(arena: std.mem.Allocator, io: std.Io, root: []const u8, name: []const u8) !bool {
    if (!absolute(name)) return false;
    const base, const path = if (isBuild(root))
        .{ ".", name }
    else if (libraryOf(name)) |library|
        .{ try sibling(arena, root, library), name[library.len + 1 ..] }
    else
        .{ root, name };
    const full = try std.fs.path.join(arena, &.{ base, path });
    std.Io.Dir.cwd().access(io, full, .{}) catch return false;
    return true;
}

/// The library `name` starts with, if any.
fn libraryOf(name: []const u8) ?[]const u8 {
    for ([_][]const u8{"commons"}) |library| {
        if (name.len > library.len and name[library.len] == '/' and std.mem.startsWith(u8, name, library)) return library;
    }
    return null;
}

/// The directories of the build itself, whose imports start at the root of the project.
fn isBuild(root: []const u8) bool {
    for ([_][]const u8{ "build/module", "build/rules", "build/tools" }) |dir| {
        if (std.mem.endsWith(u8, root, dir)) return true;
    }
    return false;
}

/// Without `.` or `..` among its parts, and not starting at the root of the file system.
fn absolute(name: []const u8) bool {
    if (name.len == 0 or name[0] == '/') return false;
    var parts = std.mem.splitScalar(u8, name, '/');
    while (parts.next()) |part| {
        if (part.len == 0 or std.mem.eql(u8, part, ".") or std.mem.eql(u8, part, "..")) return false;
    }
    return true;
}

/// The `src/main` of `library`, from the one of any project: `module/<project>/src/main`.
fn sibling(arena: std.mem.Allocator, root: []const u8, library: []const u8) ![]const u8 {
    const marker = "module/";
    const start = (std.mem.indexOf(u8, root, marker) orelse return root) + marker.len;
    const rest = root[start..];
    const end = std.mem.indexOfScalar(u8, rest, '/') orelse return root;
    return std.fmt.allocPrint(arena, "{s}{s}{s}", .{ root[0..start], library, rest[end..] });
}

test "accepts only names made of directories from the root" {
    try std.testing.expect(absolute("lang/json.zig"));
    try std.testing.expect(absolute("commons/uuid.zig"));
    try std.testing.expect(!absolute("../lang/json.zig"));
    try std.testing.expect(!absolute("./json.zig"));
    try std.testing.expect(!absolute("lang//json.zig"));
    try std.testing.expect(!absolute("/etc/x.zig"));
}

test "takes the build directories as starting at the root" {
    try std.testing.expect(isBuild("./build/tools"));
    try std.testing.expect(isBuild("build/module"));
    try std.testing.expect(!isBuild("module/server/src/main"));
}

test "finds a library from the directory of any project" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualStrings("module/commons/src/main", try sibling(arena.allocator(), "module/server/src/main", "commons"));
    try std.testing.expectEqualStrings("commons", libraryOf("commons/a.zig").?);
    try std.testing.expect(libraryOf("domain/a.zig") == null);
    try std.testing.expect(libraryOf("commons.zig") == null);
}
