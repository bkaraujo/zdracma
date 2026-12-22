//! The flow control of the functions, shared by the nesting and cognitive complexity checks.
const std = @import("std");
const Ast = std.zig.Ast;

const source = @import("build/tools/source.zig");

/// An `if`, `while`, `for` or `switch`, or a `catch` with a block (a `handler`). What starts between the tokens
/// `first` and `last` is nested in it. `chained` is the `if` of an `else if`, which doesn't nest again, and
/// `plain_else` says it has an `else` that is not one of those.
pub const Control = struct {
    function: usize,
    token: Ast.TokenIndex,
    first: Ast.TokenIndex,
    last: Ast.TokenIndex,
    handler: bool = false,
    chained: bool = false,
    plain_else: bool = false,
};

pub fn controls(arena: std.mem.Allocator, parsed: source.Parsed) ![]Control {
    const tree = &parsed.tree;
    var result: std.ArrayList(Control) = .empty;
    var chained: std.AutoHashMapUnmanaged(Ast.Node.Index, void) = .empty;
    if (parsed.functions.len == 0) return result.items;

    for (0..tree.nodes.len) |index| {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
        const token = tree.nodeMainToken(node);
        var control: Control = .{ .function = 0, .token = token, .first = 0, .last = 0 };
        var body = node;
        var otherwise: ?Ast.Node.Index = null;
        if (tree.fullIf(node)) |full| {
            otherwise = full.ast.else_expr.unwrap();
        } else if (tree.fullWhile(node)) |full| {
            otherwise = full.ast.else_expr.unwrap();
        } else if (tree.fullFor(node)) |full| {
            otherwise = full.ast.else_expr.unwrap();
        } else if (tree.nodeTag(node) == .@"catch") {
            body = tree.nodeData(node).node_and_node[1];
            if (!isBlock(tree.nodeTag(body))) continue;
            control.handler = true;
        } else if (tree.fullSwitch(node) == null) continue;

        control.function = parsed.owners[token] orelse continue;
        control.first = tree.firstToken(body);
        control.last = tree.lastToken(body);
        if (otherwise) |other| {
            if (tree.fullIf(other) != null) try chained.put(arena, other, {}) else control.plain_else = true;
        }
        // An outer `if` has a lower node index than the ones it chains, but is parsed after them.
        try result.append(arena, control);
    }
    for (result.items) |*control| {
        var nodes = chained.keyIterator();
        while (nodes.next()) |node| {
            if (tree.nodeMainToken(node.*) == control.token) control.chained = true;
        }
    }
    return result.items;
}

fn isBlock(tag: Ast.Node.Tag) bool {
    return switch (tag) {
        .block, .block_semicolon, .block_two, .block_two_semicolon => true,
        else => false,
    };
}

/// How many controls of its function `inner` is nested in, counting the handlers or not.
pub fn depth(all: []const Control, inner: Control, handlers: bool) u32 {
    var result: u32 = 0;
    for (all) |outer| {
        if (outer.chained or (outer.handler and !handlers)) continue;
        if (outer.function != inner.function or outer.token == inner.token) continue;
        if (outer.first <= inner.token and inner.token <= outer.last) result += 1;
    }
    return result;
}
