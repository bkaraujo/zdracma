//! The structs of a file and their size, shared by the fields and public functions checks.
const std = @import("std");
const Ast = std.zig.Ast;

/// The file itself has line 1.
pub const Struct = struct { line: usize, fields: u32, public_functions: u32, allowed: ?u32 };

/// Every struct of `text`, with the allowance of `key`. Files that don't parse have none.
pub fn measure(arena: std.mem.Allocator, text: [:0]const u8, comptime key: []const u8) ![]Struct {
    const tree = try Ast.parse(arena, text, .{});
    return of(arena, &tree, text, key);
}

/// `measure` over a tree already parsed from `text`.
pub fn of(arena: std.mem.Allocator, tree: *const Ast, text: []const u8, comptime key: []const u8) ![]Struct {
    var result: std.ArrayList(Struct) = .empty;
    if (tree.errors.len != 0) return result.items;

    const source = @import("build/tools/source.zig");
    try result.append(arena, count(tree, tree.containerDeclRoot().ast.members, 1, source.opening(text, key)));

    for (0..tree.nodes.len) |index| {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
        if (node == .root) continue;
        var buffer: [2]Ast.Node.Index = undefined;
        const full = tree.fullContainerDecl(&buffer, node) orelse continue;
        const token = full.ast.main_token;
        if (tree.tokenTag(token) != .keyword_struct) continue;
        const allowed = source.allowance(text[0..tree.tokenStart(token)], key);
        try result.append(arena, count(tree, full.ast.members, tree.tokenLocation(0, token).line + 1, allowed));
    }
    return result.items;
}

fn count(tree: *const Ast, members: []const Ast.Node.Index, line: usize, allowed: ?u32) Struct {
    var result: Struct = .{ .line = line, .fields = 0, .public_functions = 0, .allowed = allowed };
    for (members) |member| {
        var buffer: [1]Ast.Node.Index = undefined;
        if (tree.fullContainerField(member) != null) {
            result.fields += 1;
        } else if (tree.fullFnProto(&buffer, member)) |proto| {
            if (proto.visib_token != null) result.public_functions += 1;
        }
    }
    return result;
}

test "counts the fields and public functions of the file and of its structs" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try measure(arena.allocator(),
        \\// size: 9
        \\a: u8,
        \\pub fn f() void {}
        \\pub extern fn g() void;
        \\fn h() void {}
        \\// size: 3
        \\const S = struct { b: u8, c: u8 };
        \\const E = enum { d };
    , "size");
    try std.testing.expectEqual(2, found.len);
    try std.testing.expectEqual(1, found[0].fields);
    try std.testing.expectEqual(2, found[0].public_functions);
    try std.testing.expectEqual(9, found[0].allowed);
    try std.testing.expectEqual(2, found[1].fields);
    try std.testing.expectEqual(3, found[1].allowed);
}
