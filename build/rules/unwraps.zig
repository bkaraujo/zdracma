//! Build rule: fails when the code forces an optional with `.?` or uses `unreachable`; test blocks are free.
//! Run by `build.of_correctness.zig`; its limit, of those by function, is `unwraps` of `build.conf`.
//! The ones outside any function count for the file.
//! A `// unwraps: N` line in the comments above a function, or opening a file, raises its limit to N.
const std = @import("std");
const Ast = std.zig.Ast;

const group = @import("build/tools/group.zig");
const source = @import("build/tools/source.zig");

/// The ones outside any function are named after the file, at line 1.
pub const Place = struct { name: []const u8, line: usize, unwraps: u32, allowed: ?u32 };

pub const Context = u32;
pub const read = group.limit("unwraps");

pub fn check(unit: *group.Unit, limit: u32) !usize {
    var failures: usize = 0;
    for (try measureIn(unit.arena, try unit.parsed(), unit.text)) |place| {
        const maximum = place.allowed orelse limit;
        if (place.unwraps <= maximum) continue;
        failures += 1;
        std.debug.print("{s}/{s}:{d}: error: '{s}' has {d} '.?' or 'unreachable' (limit {d})\n", .{
            unit.root, unit.path, place.line, place.name, place.unwraps, maximum,
        });
    }
    return failures;
}

pub fn measure(arena: std.mem.Allocator, text: [:0]const u8) ![]Place {
    return measureIn(arena, try source.parse(arena, text), text);
}

fn measureIn(arena: std.mem.Allocator, parsed: source.Parsed, text: []const u8) ![]Place {
    const tree = &parsed.tree;
    if (tree.errors.len != 0) return &.{};
    const result = try arena.alloc(Place, parsed.functions.len + 1);
    for (parsed.functions, result[0..parsed.functions.len]) |function, *place| {
        place.* = .{ .name = function.name, .line = function.line, .unwraps = 0, .allowed = source.allowance(function.before, "unwraps") };
    }
    const outside = &result[parsed.functions.len];
    outside.* = .{ .name = "file", .line = 1, .unwraps = 0, .allowed = source.opening(text, "unwraps") };

    const tested = try testTokens(arena, tree);
    for (0..tree.tokens.len) |index| {
        const token: Ast.TokenIndex = @intCast(index);
        const forced = switch (tree.tokenTag(token)) {
            .keyword_unreachable => true,
            .question_mark => token > 0 and tree.tokenTag(token - 1) == .period,
            else => false,
        };
        if (!forced or tested[index]) continue;
        const owner = if (parsed.owners.len == 0) null else parsed.owners[index];
        const place = if (owner) |function| &result[function] else outside;
        place.unwraps += 1;
    }
    return result;
}

/// Which tokens are inside a `test` block.
fn testTokens(arena: std.mem.Allocator, tree: *const Ast) ![]bool {
    const result = try arena.alloc(bool, tree.tokens.len);
    @memset(result, false);
    for (0..tree.nodes.len) |index| {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
        if (tree.nodeTag(node) != .test_decl) continue;
        @memset(result[tree.firstToken(node) .. tree.lastToken(node) + 1], true);
    }
    return result;
}

test "counts forced unwraps and unreachable out of the tests" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try measure(arena.allocator(),
        \\const a = b.?;
        \\fn f(c: ?*const fn () ?u8) void {
        \\    _ = c.?() orelse unreachable;
        \\}
        \\test {
        \\    _ = d.?;
        \\}
    );
    try std.testing.expectEqual(2, found.len);
    try std.testing.expectEqual(2, found[0].unwraps);
    try std.testing.expectEqual(1, found[1].unwraps);
}
