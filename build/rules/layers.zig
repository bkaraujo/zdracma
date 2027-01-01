//! Build rule: fails when a file imports a module of a layer it must not depend on.
//! Run by `build.of_architecture.zig`; its rules are the `layer` lines of `build.conf`,
//! as `<files>: <forbidden modules>`, names separated by spaces and paths from the directory.
//! A name ending in `/` is a whole directory; among the files, one starting with `!` is left out.
//! There is no comment that allows an exception.
const std = @import("std");

const conf = @import("build/tools/conf.zig");
const group = @import("build/tools/group.zig");
const paths = @import("build/tools/unit_path.zig");

/// A `layer` line: the files and the modules they must not import, each side with its names separated by spaces.
pub const Rule = struct { files: []const u8, forbidden: []const u8 };

/// The `layer` lines of the settings, in order.
pub const Context = []const Rule;

pub fn read(arena: std.mem.Allocator, settings: conf.Conf) ![]const Rule {
    const lines = try settings.texts(arena, "layer");
    const rules = try arena.alloc(Rule, lines.len);
    for (lines, rules) |line, *rule| {
        rule.* = parseRule(line) orelse std.process.fatal("{s}: 'layer = {s}': expected '<files>: <modules>'", .{ settings.file("layer"), line });
    }
    return rules;
}

fn parseRule(line: []const u8) ?Rule {
    const colon = std.mem.indexOfScalar(u8, line, ':') orelse return null;
    return .{ .files = line[0..colon], .forbidden = line[colon + 1 ..] };
}

pub fn check(unit: *group.Unit, rules: []const Rule) !usize {
    const arena = unit.arena;
    const tree = (try unit.parsed()).tree;
    if (tree.errors.len != 0) return 0;

    const source = @import("build/tools/source.zig");
    const imports = try source.imports(arena, &tree);
    var failures: usize = 0;
    const project = paths.projectOf(unit.root);
    const path = try std.fmt.allocPrint(arena, "{s}/{s}", .{ project, unit.path });
    for (imports.keys(), imports.values()) |name, line| {
        if (!forbidden(rules, path, try qualified(arena, project, name))) continue;
        failures += 1;
        std.debug.print("{s}/{s}:{d}: error: this layer must not import '{s}'\n", .{ unit.root, unit.path, line, name });
    }
    return failures;
}

/// An import as the rules name it: `<project>/<path>`. `commons/...` is that library from any project.
fn qualified(arena: std.mem.Allocator, project: []const u8, name: []const u8) ![]const u8 {
    if (!std.mem.endsWith(u8, name, ".zig")) return name;
    if (std.mem.startsWith(u8, name, "commons/")) return name;
    return std.fmt.allocPrint(arena, "{s}/{s}", .{ project, name });
}

pub fn forbidden(rules: []const Rule, path: []const u8, module: []const u8) bool {
    for (rules) |rule| {
        if (paths.takes(rule.files, path) and paths.matches(rule.forbidden, module)) return true;
    }
    return false;
}

test "forbids the modules of a rule only to its files" {
    const rules = [_]Rule{parseRule("libs/ sys.zig: ui/ client.zig").?};
    try std.testing.expect(forbidden(&rules, "libs/a.zig", "ui/b.zig"));
    try std.testing.expect(forbidden(&rules, "sys.zig", "client.zig"));
    try std.testing.expect(!forbidden(&rules, "libs/a.zig", "log.zig"));
    try std.testing.expect(!forbidden(&rules, "ui/b.zig", "client.zig"));
}

test "keeps a directory private to its files and to its interface" {
    const rules = [_]Rule{parseRule("libs/ !libs/log.zig !libs/log/: libs/log/").?};
    try std.testing.expect(forbidden(&rules, "libs/a.zig", "libs/log/types.zig"));
    try std.testing.expect(!forbidden(&rules, "libs/a.zig", "libs/log.zig"));
    try std.testing.expect(!forbidden(&rules, "libs/log.zig", "libs/log/types.zig"));
    try std.testing.expect(!forbidden(&rules, "libs/log/b.zig", "libs/log/types.zig"));
}

test "qualifies the imports of a project" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualStrings("server/a.zig", try qualified(arena.allocator(), "server", "a.zig"));
    try std.testing.expectEqualStrings("commons/a.zig", try qualified(arena.allocator(), "server", "commons/a.zig"));
    try std.testing.expectEqualStrings("server/domain/a.zig", try qualified(arena.allocator(), "server", "domain/a.zig"));
    try std.testing.expectEqualStrings("std", try qualified(arena.allocator(), "server", "std"));
}
