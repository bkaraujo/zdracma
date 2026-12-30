//! Build rule: fails when a file logs with a scope other than its `module_name`, or names it after something other
//! than its directory (`docs/ARQUITETURA.md`, "Logging"): the name of the project and the dotted directory; at the root,
//! the project alone, but in `commons` the file name after it. Test blocks aside. Run by `build.of_standards.zig`. The files of `log_forward` of
//! `build.conf` pass on a scope they are given; there is no comment that allows an exception.
const std = @import("std");
const Ast = std.zig.Ast;

const conf = @import("build/tools/conf.zig");
const group = @import("build/tools/group.zig");

/// The `log_forward` lines: the files that are not checked.
pub const Context = []const []const u8;

pub fn read(arena: std.mem.Allocator, settings: conf.Conf) ![]const []const u8 {
    return settings.texts(arena, "log_forward");
}

/// The functions of `logger` that take the scope as their first argument.
const levels = std.StaticStringMap(void).initComptime(.{
    .{"verbose"}, .{"trace"}, .{"debug"}, .{"info"}, .{"warn"}, .{"@\"error\""}, .{"fatal"},
});

pub fn check(unit: *group.Unit, forwarders: []const []const u8) !usize {
    const tree = (try unit.parsed()).tree;
    if (tree.errors.len != 0) return 0;

    const paths = @import("build/tools/unit_path.zig");
    const project = paths.projectOf(unit.root);
    const path = try std.fmt.allocPrint(unit.arena, "{s}/{s}", .{ project, unit.path });
    for (forwarders) |names| {
        if (paths.matches(names, path)) return 0;
    }
    const expected = try scopeOf(unit.arena, project, unit.path);
    const source = @import("build/tools/source.zig");
    const tested = try source.testTokens(unit.arena, &tree);
    var failures: usize = 0;
    for (0..tree.tokens.len) |at| {
        const index: Ast.TokenIndex = @intCast(at);
        if (tested[at]) continue;
        if (declared(&tree, index)) |text| {
            if (std.mem.eql(u8, text, expected)) continue;
            failures += 1;
            std.debug.print("{s}/{s}:{d}: error: module_name must be \"{s}\"\n", .{ unit.root, unit.path, line(&tree, index), expected });
        } else if (foreignScope(&tree, index)) {
            failures += 1;
            std.debug.print("{s}/{s}:{d}: error: the scope of a log call must be module_name\n", .{ unit.root, unit.path, line(&tree, index) });
        }
    }
    return failures;
}

fn line(tree: *const Ast, token: Ast.TokenIndex) usize {
    return tree.tokenLocation(0, token).line + 1;
}

/// The text given to `module_name` when `index` is its declaration.
fn declared(tree: *const Ast, index: Ast.TokenIndex) ?[]const u8 {
    if (tree.tokenTag(index) != .identifier or !std.mem.eql(u8, tree.tokenSlice(index), "module_name")) return null;
    if (index == 0 or tree.tokenTag(index - 1) != .keyword_const) return null;
    var at = index + 1;
    while (at < tree.tokens.len) : (at += 1) {
        switch (tree.tokenTag(at)) {
            .string_literal => {
                const text = tree.tokenSlice(at);
                return text[1 .. text.len - 1];
            },
            .semicolon => break,
            else => {},
        }
    }
    return null;
}

/// Whether `index` starts `logger.<level>(x` with `x` other than `module_name`.
fn foreignScope(tree: *const Ast, index: Ast.TokenIndex) bool {
    if (index + 4 >= tree.tokens.len) return false;
    if (tree.tokenTag(index) != .identifier or !std.mem.eql(u8, tree.tokenSlice(index), "logger")) return false;
    if (tree.tokenTag(index + 1) != .period or !levels.has(tree.tokenSlice(index + 2))) return false;
    if (tree.tokenTag(index + 3) != .l_paren) return false;
    return !std.mem.eql(u8, tree.tokenSlice(index + 4), "module_name");
}

fn scopeOf(arena: std.mem.Allocator, project: []const u8, path: []const u8) ![]const u8 {
    const dir = std.fs.path.dirname(path) orelse {
        if (!std.mem.eql(u8, project, "commons")) return project;
        return std.fmt.allocPrint(arena, "{s}.{s}", .{ project, path[0 .. path.len - ".zig".len] });
    };
    const dotted = try std.mem.replaceOwned(u8, arena, dir, "/", ".");
    return std.fmt.allocPrint(arena, "{s}.{s}", .{ project, dotted });
}

test "names the scope after the directory" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("commons.clock", try scopeOf(a, "commons", "clock.zig"));
    try std.testing.expectEqualStrings("commons.protocol.http", try scopeOf(a, "commons", "protocol/http/client.zig"));
    try std.testing.expectEqualStrings("dracma", try scopeOf(a, "dracma", "main.zig"));
    try std.testing.expectEqualStrings("dracma.infrastructure.config", try scopeOf(a, "dracma", "infrastructure/config/config.zig"));
}

test "tells a declaration and a foreign scope apart" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const tree = try Ast.parse(arena.allocator(),
        \\const module_name: []const u8 = "a.b";
        \\fn f() void { logger.info("x", "", .{}); logger.warn(module_name, "", .{}); }
    , .{});
    var names: usize = 0;
    var foreign: usize = 0;
    for (0..tree.tokens.len) |at| {
        if (declared(&tree, @intCast(at))) |text| {
            try std.testing.expectEqualStrings("a.b", text);
            names += 1;
        }
        foreign += @intFromBool(foreignScope(&tree, @intCast(at)));
    }
    try std.testing.expectEqual(1, names);
    try std.testing.expectEqual(1, foreign);
}
