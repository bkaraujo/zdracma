//! Build rule: fails when a file names something `build.conf` bans to it, test blocks aside.
//! Run by `build.of_standards.zig`; its rules are the `ban` lines, `ban = <files>: <names>`: files as in `layer`, one
//! starting with `!` left out; a name is a dotted chain (`std.log`, `Thread.spawn`, `f64`) found anywhere in the chains
//! of identifiers of the code. There is no comment that allows an exception.
const std = @import("std");
const Ast = std.zig.Ast;

const conf = @import("build/tools/conf.zig");
const group = @import("build/tools/group.zig");
const paths = @import("build/tools/unit_path.zig");

/// A `ban` line: both sides are names separated by spaces, and in `files` one starting with `!` is left out.
pub const Ban = struct { files: []const u8, names: []const u8 };

/// The `ban` lines of the settings, in order.
pub const Context = []const Ban;

pub fn read(arena: std.mem.Allocator, settings: conf.Conf) ![]const Ban {
    const lines = try settings.texts(arena, "ban");
    const bans = try arena.alloc(Ban, lines.len);
    for (lines, bans) |line, *ban| {
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse
            std.process.fatal("{s}: 'ban = {s}': expected '<files>: <names>'", .{ settings.file("ban"), line });
        ban.* = .{ .files = line[0..colon], .names = line[colon + 1 ..] };
    }
    return bans;
}

pub fn check(unit: *group.Unit, bans: []const Ban) !usize {
    const tree = (try unit.parsed()).tree;
    if (tree.errors.len != 0) return 0;
    const path = try std.fmt.allocPrint(unit.arena, "{s}/{s}", .{ paths.projectOf(unit.root), unit.path });
    var failures: usize = 0;
    for (try find(unit.arena, &tree, bans, path)) |found| {
        failures += 1;
        std.debug.print("{s}/{s}:{d}: error: '{s}' is banned here (`ban` of build.conf)\n", .{ unit.root, unit.path, found.line, found.name });
    }
    return failures;
}

/// A banned name used in a file, as the `ban` line writes it; `line` counts from 1.
pub const Found = struct { name: []const u8, line: usize };

pub fn find(arena: std.mem.Allocator, tree: *const Ast, bans: []const Ban, path: []const u8) ![]const Found {
    const source = @import("build/tools/source.zig");
    const tested = try source.testTokens(arena, tree);
    var result: std.ArrayList(Found) = .empty;
    var chain: std.ArrayList([]const u8) = .empty;
    var index: Ast.TokenIndex = 0;
    while (index < tree.tokens.len) : (index += 1) {
        if (tree.tokenTag(index) != .identifier or tested[index]) continue;
        chain.clearRetainingCapacity();
        try chain.append(arena, tree.tokenSlice(index));
        const first = index;
        while (index + 2 < tree.tokens.len and tree.tokenTag(index + 1) == .period and tree.tokenTag(index + 2) == .identifier) {
            index += 2;
            try chain.append(arena, tree.tokenSlice(index));
        }
        for (bans) |ban| {
            if (!applies(ban.files, path)) continue;
            var names = std.mem.tokenizeScalar(u8, ban.names, ' ');
            while (names.next()) |name| {
                if (!contains(chain.items, name)) continue;
                try result.append(arena, .{ .name = name, .line = tree.tokenLocation(0, first).line + 1 });
            }
        }
    }
    return result.items;
}

/// Whether `files` take `path` in and none of its `!` names leaves it out.
fn applies(files: []const u8, path: []const u8) bool {
    var items = std.mem.tokenizeScalar(u8, files, ' ');
    var taken = false;
    while (items.next()) |item| {
        if (item[0] == '!') {
            if (paths.matches(item[1..], path)) return false;
        } else if (paths.matches(item, path)) taken = true;
    }
    return taken;
}

/// Whether the parts of the dotted `name` are consecutive in `chain`.
fn contains(chain: []const []const u8, name: []const u8) bool {
    for (0..chain.len) |start| {
        var parts = std.mem.splitScalar(u8, name, '.');
        var at = start;
        while (parts.next()) |part| : (at += 1) {
            if (at == chain.len or !std.mem.eql(u8, chain[at], part)) break;
        } else return true;
    }
    return false;
}

test "finds the banned chains out of the tests, in the files of the ban" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const tree = try Ast.parse(arena.allocator(),
        \\const log = std.log.scoped(.a);
        \\fn f(x: f64) void {
        \\    Thread.spawn();
        \\    other.log();
        \\}
        \\test {
        \\    _ = std.log;
        \\}
    , .{});
    const bans = [_]Ban{.{ .files = "a/ !a/b.zig", .names = "std.log Thread.spawn f64" }};
    const found = try find(arena.allocator(), &tree, &bans, "a/x.zig");
    try std.testing.expectEqual(3, found.len);
    try std.testing.expectEqual(2, found[1].line);
    try std.testing.expectEqual(0, (try find(arena.allocator(), &tree, &bans, "a/b.zig")).len);
    try std.testing.expectEqual(0, (try find(arena.allocator(), &tree, &bans, "c.zig")).len);
}
