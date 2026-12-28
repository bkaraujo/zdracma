//! What the rules of `build/rules` share: finding the functions of a file and the `// <key>: N` comments that raise
//! a limit. `group.zig` reads the files.
const std = @import("std");
const Ast = std.zig.Ast;

/// `before` is the source up to the function, where its comments are.
pub const Function = struct { name: []const u8, line: usize, node: Ast.Node.Index, before: []const u8 };

/// `owners` has, for each token of `tree`, the index in `functions` of the innermost one that contains it.
pub const Parsed = struct { tree: Ast, functions: []const Function, owners: []const ?usize };

/// The functions with a body of `text`. Files that don't parse have none: they are left to the compiler.
pub fn parse(arena: std.mem.Allocator, text: [:0]const u8) !Parsed {
    const tree = try Ast.parse(arena, text, .{});
    if (tree.errors.len != 0) return .{ .tree = tree, .functions = &.{}, .owners = &.{} };

    var nodes: std.ArrayList(Ast.Node.Index) = .empty;
    for (0..tree.nodes.len) |index| {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
        if (tree.nodeTag(node) == .fn_decl) try nodes.append(arena, node);
    }
    // Outer functions first, so the nested ones take their tokens back.
    std.mem.sort(Ast.Node.Index, nodes.items, &tree, startsBefore);

    const functions = try arena.alloc(Function, nodes.items.len);
    const owners = try arena.alloc(?usize, tree.tokens.len);
    @memset(owners, null);
    for (nodes.items, functions, 0..) |node, *function, index| {
        var buffer: [1]Ast.Node.Index = undefined;
        const proto = tree.fullFnProto(&buffer, node).?;
        const first = tree.firstToken(node);
        @memset(owners[first .. tree.lastToken(node) + 1], index);
        function.* = .{
            .name = tree.tokenSlice(proto.name_token.?),
            .line = tree.tokenLocation(0, first).line + 1,
            .node = node,
            .before = text[0..tree.tokenStart(first)],
        };
    }
    return .{ .tree = tree, .functions = functions, .owners = owners };
}

fn startsBefore(tree: *const Ast, left: Ast.Node.Index, right: Ast.Node.Index) bool {
    return tree.firstToken(left) < tree.firstToken(right);
}

/// The `// <key>: N` among the comment lines that end `before`.
pub fn allowance(before: []const u8, comptime key: []const u8) ?u32 {
    var lines = std.mem.splitBackwardsScalar(u8, before, '\n');
    _ = lines.next(); // the indentation of the function's own line
    while (lines.next()) |line| {
        const text = std.mem.trim(u8, line, " \t\r");
        if (!std.mem.startsWith(u8, text, "//")) break;
        if (raised(text, key)) |number| return number;
    }
    return null;
}

/// The `// <key>: N` among the comment lines that open a file.
pub fn opening(text: []const u8, comptime key: []const u8) ?u32 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "//")) break;
        if (raised(line, key)) |number| return number;
    }
    return null;
}

/// The module names of the `@import`s of `tree`, each once, with the line of the first.
pub fn imports(arena: std.mem.Allocator, tree: *const Ast) !std.array_hash_map.String(usize) {
    var result: std.array_hash_map.String(usize) = .empty;
    for (0..tree.tokens.len) |index| {
        const token: Ast.TokenIndex = @intCast(index);
        if (!isImport(tree, token)) continue;
        const entry = try result.getOrPut(arena, importName(tree, token));
        if (!entry.found_existing) entry.value_ptr.* = tree.tokenLocation(0, token).line + 1;
    }
    return result;
}

/// Whether `token` is an `@import`.
pub fn isImport(tree: *const Ast, token: Ast.TokenIndex) bool {
    return tree.tokenTag(token) == .builtin and std.mem.eql(u8, tree.tokenSlice(token), "@import");
}

/// The module the `@import` at `token` names.
pub fn importName(tree: *const Ast, token: Ast.TokenIndex) []const u8 {
    return std.mem.trim(u8, tree.tokenSlice(token + 2), "\"");
}

/// Which tokens are inside the body of a function (its signature is not) or a `test` block.
pub fn bodyTokens(arena: std.mem.Allocator, tree: *const Ast) ![]bool {
    const result = try testTokens(arena, tree);
    for (0..tree.nodes.len) |index| {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
        if (tree.nodeTag(node) != .fn_decl) continue;
        const body = tree.nodeData(node).node_and_node[1];
        @memset(result[tree.firstToken(body) .. tree.lastToken(body) + 1], true);
    }
    return result;
}

/// Which tokens are inside a `test` block.
pub fn testTokens(arena: std.mem.Allocator, tree: *const Ast) ![]bool {
    const result = try arena.alloc(bool, tree.tokens.len);
    @memset(result, false);
    for (0..tree.nodes.len) |index| {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
        if (tree.nodeTag(node) != .test_decl) continue;
        @memset(result[tree.firstToken(node) .. tree.lastToken(node) + 1], true);
    }
    return result;
}

/// The N of a `// <key>: N` line.
pub fn raised(line: []const u8, comptime key: []const u8) ?u32 {
    const marker = "// " ++ key ++ ":";
    if (!std.mem.startsWith(u8, line, marker)) return null;
    return std.fmt.parseInt(u32, std.mem.trim(u8, line[marker.len..], " \r"), 10) catch null;
}

test "finds the functions, their tokens and the allowance" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const parsed = try parse(arena.allocator(),
        \\// size: 20
        \\/// Doc.
        \\fn outer() void {
        \\    const S = struct {
        \\        fn inner() void {}
        \\    };
        \\}
    );
    try std.testing.expectEqual(2, parsed.functions.len);
    try std.testing.expectEqualStrings("outer", parsed.functions[0].name);
    try std.testing.expectEqual(3, parsed.functions[0].line);
    try std.testing.expectEqual(20, allowance(parsed.functions[0].before, "size"));
    try std.testing.expectEqualStrings("inner", parsed.functions[1].name);
    try std.testing.expectEqual(null, allowance(parsed.functions[1].before, "size"));
    try std.testing.expectEqual(1, parsed.owners[parsed.tree.firstToken(parsed.functions[1].node)]);
}
