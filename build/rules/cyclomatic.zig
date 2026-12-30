//! Build rule: fails when a function's cyclomatic complexity is above the limit.
//! Run by `build.of_complexity.zig`; its limit is `complexity` of `build.conf`.
//! Complexity is 1 plus one for each `if`, `while`, `for`, `and`, `or`, `catch`,
//! `orelse` and `switch` prong (`else` excluded). A nested function counts on its own.
//! A `// complexity: N` line in the comments above a function raises its limit to N.
const std = @import("std");
const Ast = std.zig.Ast;

const group = @import("build/tools/group.zig");
const source = @import("build/tools/source.zig");

/// The complexity of a function; `allowed` is the limit in the comments above it, null when they give none.
pub const Function = struct { name: []const u8, line: usize, complexity: u32, allowed: ?u32 };

pub const Context = u32;
pub const read = group.limit("complexity");

pub fn check(unit: *group.Unit, limit: u32) !usize {
    var failures: usize = 0;
    for (try measureIn(unit.arena, try unit.parsed())) |function| {
        const maximum = function.allowed orelse limit;
        if (function.complexity <= maximum) continue;
        failures += 1;
        std.debug.print("{s}/{s}:{d}: error: '{s}' has cyclomatic complexity {d} (limit {d})\n", .{
            unit.root, unit.path, function.line, function.name, function.complexity, maximum,
        });
    }
    return failures;
}

pub fn measure(arena: std.mem.Allocator, text: [:0]const u8) ![]Function {
    return measureIn(arena, try source.parse(arena, text));
}

fn measureIn(arena: std.mem.Allocator, parsed: source.Parsed) ![]Function {
    const result = try arena.alloc(Function, parsed.functions.len);
    for (parsed.functions, result) |function, *measured| {
        measured.* = .{
            .name = function.name,
            .line = function.line,
            .complexity = 1,
            .allowed = source.allowance(function.before, "complexity"),
        };
    }

    for (parsed.owners, 0..) |owner, index| {
        const function = owner orelse continue;
        if (isBranch(&parsed.tree, @intCast(index))) result[function].complexity += 1;
    }
    return result;
}

fn isBranch(tree: *const Ast, token: Ast.TokenIndex) bool {
    return switch (tree.tokenTag(token)) {
        .keyword_if, .keyword_while, .keyword_for, .keyword_and, .keyword_or, .keyword_catch, .keyword_orelse => true,
        // Only `switch` prongs use `=>`.
        .equal_angle_bracket_right => tree.tokenTag(token - 1) != .keyword_else,
        else => false,
    };
}

test "counts branches, apart from nested functions, and reads the allowance" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try measure(arena.allocator(),
        \\// complexity: 20
        \\/// Doc.
        \\fn outer(a: bool, b: ?u8) void {
        \\    if (a and b != null or a) {}
        \\    const S = struct {
        \\        fn inner(c: u8) void {
        \\            switch (c) {
        \\                0, 1 => {},
        \\                2 => {},
        \\                else => {},
        \\            }
        \\        }
        \\    };
        \\    for (0..b orelse 0) |_| S.inner(0);
        \\}
    );
    try std.testing.expectEqual(2, found.len);
    try std.testing.expectEqualStrings("outer", found[0].name);
    try std.testing.expectEqual(6, found[0].complexity);
    try std.testing.expectEqual(20, found[0].allowed);
    try std.testing.expectEqualStrings("inner", found[1].name);
    try std.testing.expectEqual(3, found[1].complexity);
    try std.testing.expectEqual(null, found[1].allowed);
}
