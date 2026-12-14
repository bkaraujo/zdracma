//! Build module: fails when a file imports a module of a layer it must not depend on.
//! `build.zig` finds it and runs it as `layers <build.conf> <directory>...`; its rules are the `layer` lines of
//! that file, as `<files>: <forbidden modules>`, names separated by spaces and paths from the directory.
//! A name ending in `/` is a whole directory. There is no comment that allows an exception.
const std = @import("std");
const conf = @import("build/tools/conf.zig");
const source = @import("build/tools/source.zig");

pub const Rule = struct { files: []const u8, forbidden: []const u8 };

pub fn main(init: std.process.Init) !void {
    try source.configured(init, []const Rule, readRules, report);
}

fn readRules(arena: std.mem.Allocator, settings: conf.Conf) ![]const Rule {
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

fn report(arena: std.mem.Allocator, file: source.File, rules: []const Rule) !usize {
    const tree = try std.zig.Ast.parse(arena, file.text, .{});
    if (tree.errors.len != 0) return 0;
    const imports = try source.imports(arena, &tree);
    var failures: usize = 0;
    const project = projectOf(file.root);
    const path = try std.fmt.allocPrint(arena, "{s}/{s}", .{ project, file.path });
    for (imports.keys(), imports.values()) |name, line| {
        if (!forbidden(rules, path, try qualified(arena, project, name))) continue;
        failures += 1;
        std.debug.print("{s}/{s}:{d}: error: this layer must not import '{s}'\n", .{ file.root, file.path, line, name });
    }
    return failures;
}

/// The project of a directory `module/<project>/src/main`; any other directory is its own project.
/// The build passes the directory as `./module/<project>/src/main`.
fn projectOf(given: []const u8) []const u8 {
    const root = if (std.mem.startsWith(u8, given, "./")) given[2..] else given;
    const prefix = "module/";
    if (!std.mem.startsWith(u8, root, prefix)) return root;
    const rest = root[prefix.len..];
    return rest[0 .. std.mem.indexOfScalar(u8, rest, '/') orelse rest.len];
}

/// An import as the rules name it: `<project>/<path>`. `commons/...` and `domain/...` are those libraries from any project.
fn qualified(arena: std.mem.Allocator, project: []const u8, name: []const u8) ![]const u8 {
    if (!std.mem.endsWith(u8, name, ".zig")) return name;
    if (std.mem.startsWith(u8, name, "commons/") or std.mem.startsWith(u8, name, "domain/")) return name;
    return std.fmt.allocPrint(arena, "{s}/{s}", .{ project, name });
}

pub fn forbidden(rules: []const Rule, path: []const u8, module: []const u8) bool {
    for (rules) |rule| {
        if (matches(rule.files, path) and matches(rule.forbidden, module)) return true;
    }
    return false;
}

fn matches(names: []const u8, path: []const u8) bool {
    var items = std.mem.tokenizeScalar(u8, names, ' ');
    while (items.next()) |name| {
        if (std.mem.eql(u8, name, path)) return true;
        if (std.mem.endsWith(u8, name, "/") and std.mem.startsWith(u8, path, name)) return true;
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

test "names a project by its directory and qualifies its imports" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectEqualStrings("server", projectOf("module/server/src/main"));
    try std.testing.expectEqualStrings("domain", projectOf("./module/domain/src/main"));
    try std.testing.expectEqualStrings("server/a.zig", try qualified(arena.allocator(), "server", "a.zig"));
    try std.testing.expectEqualStrings("commons/a.zig", try qualified(arena.allocator(), "server", "commons/a.zig"));
    try std.testing.expectEqualStrings("domain/a.zig", try qualified(arena.allocator(), "server", "domain/a.zig"));
    try std.testing.expectEqualStrings("std", try qualified(arena.allocator(), "server", "std"));
}
