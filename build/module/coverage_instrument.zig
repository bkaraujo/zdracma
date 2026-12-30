//! Copies a source tree, run as `coverage_instrument <source directory> <output directory>`, with every branch of
//! its functions calling `coverage_probe.zig`, and writes the branches to `<output directory>/branches.tsv`, one
//! `<id> <decision> <file> <line> <kind>` line, tab separated, each.
//! The branches are both ways of `if`, `while`, `orelse` and `catch`, and every prong of `switch`; a way that is
//! `unreachable` or `@panic` is not one. `try`, `and`, `or` and `for` are not branches.
//! Left as they are: test blocks, `comptime` blocks, functions returning `type` (run at compile time), and the
//! functions, or files, with a `// coverage: off` line in the comments above them, or opening them.
const std = @import("std");
const Ast = std.zig.Ast;

const source = @import("build/tools/source.zig");

const call = "@import(\"coverage_probe\").";

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 3) std.process.fatal("usage: {s} <source directory> <output directory>", .{args[0]});

    const from = try std.Io.Dir.cwd().openDir(io, args[1], .{ .iterate = true });
    defer from.close(io);
    const to = try std.Io.Dir.cwd().createDirPathOpen(io, args[2], .{});
    defer to.close(io);

    var branches: std.Io.Writer.Allocating = .init(arena);
    var next: u32 = 0;
    var walker = try from.walk(arena);
    defer walker.deinit();
    while (try walker.next(io)) |item| {
        switch (item.kind) {
            .directory => try to.createDirPath(io, item.path),
            .file => {
                const text = try from.readFileAllocOptions(io, item.path, arena, .unlimited, .of(u8), 0);
                const output = if (std.mem.endsWith(u8, item.path, ".zig"))
                    try instrument(arena, text, item.path, &next, &branches.writer)
                else
                    text;
                try to.writeFile(io, .{ .sub_path = item.path, .data = output });
            },
            else => {},
        }
    }

    const probe = @import("build/tools/coverage_probe.zig");
    if (next > probe.capacity) std.process.fatal("{d} branches, more than the {d} of coverage_probe.zig", .{ next, probe.capacity });
    try to.writeFile(io, .{ .sub_path = "branches.tsv", .data = branches.written() });
}

/// Text put at `offset`. At one offset the ends of nodes go before the starts; the outer node starts first and
/// ends last.
const Insert = struct {
    offset: usize,
    end: bool,
    span: usize,
    text: []const u8,

    fn before(_: void, a: Insert, b: Insert) bool {
        if (a.offset != b.offset) return a.offset < b.offset;
        if (a.end != b.end) return a.end;
        return if (a.end) a.span < b.span else a.span > b.span;
    }
};

/// The rewriting of one file. `next` (the next free id) and `branches` (`branches.tsv`) go on from file to file;
/// `inserts` is what goes into this one.
const Rewrite = struct {
    arena: std.mem.Allocator,
    tree: *const Ast,
    path: []const u8,
    next: *u32,
    branches: *std.Io.Writer,
    inserts: std.ArrayList(Insert) = .empty,

    /// A new decision of `count` ids, the first returned.
    fn ids(rewrite: *Rewrite, count: u32) u32 {
        const first = rewrite.next.*;
        rewrite.next.* += count;
        return first;
    }

    fn branch(rewrite: *Rewrite, id: u32, group: u32, node: Ast.Node.Index, kind: []const u8) !void {
        const line = rewrite.tree.tokenLocation(0, rewrite.tree.firstToken(node)).line + 1;
        try rewrite.branches.print("{d}\t{d}\t{s}\t{d}\t{s}\n", .{ id, group, rewrite.path, line, kind });
    }

    /// `prefix` before `node` and `suffix` after it.
    fn wrap(rewrite: *Rewrite, node: Ast.Node.Index, prefix: []const u8, suffix: []const u8) !void {
        const tree = rewrite.tree;
        const start = tree.tokenStart(tree.firstToken(node));
        const last = tree.lastToken(node);
        const end = tree.tokenStart(last) + tree.tokenSlice(last).len;
        try rewrite.inserts.append(rewrite.arena, .{ .offset = start, .end = false, .span = end - start, .text = prefix });
        try rewrite.inserts.append(rewrite.arena, .{ .offset = end, .end = true, .span = end - start, .text = suffix });
    }

    /// The condition `node` reports its decision, `id`; by pointer when its payload is captured by pointer.
    fn condition(rewrite: *Rewrite, id: u32, node: Ast.Node.Index, payload: ?Ast.TokenIndex) !void {
        const by_pointer = if (payload) |token| rewrite.tree.tokenTag(token) == .asterisk else false;
        if (by_pointer) {
            try rewrite.wrap(node, try std.fmt.allocPrint(rewrite.arena, call ++ "ref({d}, &(", .{id}), ")).*");
        } else {
            try rewrite.wrap(node, try std.fmt.allocPrint(rewrite.arena, call ++ "cond({d}, ", .{id}), ")");
        }
    }

    /// Both ways of an `if` or `while`; the ways that end in `unreachable` or `@panic` are not branches.
    fn decision(rewrite: *Rewrite, kind: []const u8, cond: Ast.Node.Index, payload: ?Ast.TokenIndex, then: Ast.Node.Index, otherwise: ?Ast.Node.Index) !void {
        const id = rewrite.ids(2);
        try rewrite.condition(id, cond, payload);
        if (!rewrite.dead(then)) try rewrite.branch(id, id, cond, try rewrite.label(kind, "true"));
        if (otherwise == null or !rewrite.dead(otherwise.?)) try rewrite.branch(id + 1, id, cond, try rewrite.label(kind, "false"));
    }

    fn label(rewrite: *Rewrite, kind: []const u8, way: []const u8) ![]const u8 {
        return std.fmt.allocPrint(rewrite.arena, "{s} {s}", .{ kind, way });
    }

    /// `a orelse b` and `a catch b`: the decision is `a`'s, unless `b` is `unreachable` or `@panic`.
    fn fallback(rewrite: *Rewrite, node: Ast.Node.Index, kind: []const u8, ways: [2][]const u8) !void {
        const lhs, const rhs = rewrite.tree.nodeData(node).node_and_node;
        if (rewrite.dead(rhs)) return;
        const id = rewrite.ids(2);
        try rewrite.wrap(lhs, try std.fmt.allocPrint(rewrite.arena, call ++ "cond({d}, ", .{id}), ")");
        try rewrite.branch(id, id, node, try rewrite.label(kind, ways[0]));
        try rewrite.branch(id + 1, id, node, try rewrite.label(kind, ways[1]));
    }

    /// Every prong of a `switch` that is not `unreachable` or `@panic`.
    fn prongs(rewrite: *Rewrite, node: Ast.Node.Index) !void {
        const tree = rewrite.tree;
        const full = tree.fullSwitch(node).?;
        const group = rewrite.ids(1);
        var by_pointer = false;
        for (full.ast.cases) |case_node| {
            const case = tree.fullSwitchCase(case_node).?;
            if (case.payload_token) |token| by_pointer = by_pointer or tree.tokenTag(token) == .asterisk;
        }
        if (by_pointer) {
            try rewrite.wrap(full.ast.condition, try std.fmt.allocPrint(rewrite.arena, call ++ "operandRef({d}, &(", .{group}), ")).*");
        } else {
            try rewrite.wrap(full.ast.condition, try std.fmt.allocPrint(rewrite.arena, call ++ "operand({d}, ", .{group}), ")");
        }
        for (full.ast.cases) |case_node| {
            const body = tree.fullSwitchCase(case_node).?.ast.target_expr;
            if (rewrite.dead(body)) continue;
            const id = rewrite.ids(1);
            // An assignment is not an expression: it goes in a block.
            if (assignment(tree.nodeTag(body))) {
                try rewrite.wrap(body, try std.fmt.allocPrint(rewrite.arena, "{{ _ = " ++ call ++ "hit({d}); ", .{id}), "; }");
            } else {
                try rewrite.wrap(body, try std.fmt.allocPrint(rewrite.arena, "if (" ++ call ++ "hit({d})) (", .{id}), ") else unreachable");
            }
            try rewrite.branch(id, group, case_node, "switch prong");
        }
    }

    /// `unreachable` or `@panic(...)`: a way that is not meant to be taken.
    fn dead(rewrite: *Rewrite, node: Ast.Node.Index) bool {
        const tree = rewrite.tree;
        return switch (tree.nodeTag(node)) {
            .unreachable_literal => true,
            .builtin_call_two, .builtin_call_two_comma, .builtin_call, .builtin_call_comma => std.mem.eql(u8, tree.tokenSlice(tree.nodeMainToken(node)), "@panic"),
            .grouped_expression => rewrite.dead(tree.nodeData(node).node_and_token[0]),
            else => false,
        };
    }

    fn visit(rewrite: *Rewrite, node: Ast.Node.Index) !void {
        const tree = rewrite.tree;
        switch (tree.nodeTag(node)) {
            .if_simple, .@"if" => {
                const full = tree.fullIf(node).?;
                try rewrite.decision("if", full.ast.cond_expr, full.payload_token, full.ast.then_expr, full.ast.else_expr.unwrap());
            },
            .while_simple, .while_cont, .@"while" => {
                const full = tree.fullWhile(node).?;
                try rewrite.decision("while", full.ast.cond_expr, full.payload_token, full.ast.then_expr, full.ast.else_expr.unwrap());
            },
            .@"orelse" => try rewrite.fallback(node, "orelse", .{ "value", "null" }),
            .@"catch" => try rewrite.fallback(node, "catch", .{ "value", "error" }),
            .@"switch", .switch_comma => try rewrite.prongs(node),
            else => {},
        }
    }
};

fn assignment(tag: Ast.Node.Tag) bool {
    return switch (tag) {
        .assign,
        .assign_destructure,
        .assign_mul,
        .assign_div,
        .assign_mod,
        .assign_add,
        .assign_sub,
        .assign_shl,
        .assign_shl_sat,
        .assign_shr,
        .assign_bit_and,
        .assign_bit_xor,
        .assign_bit_or,
        .assign_mul_wrap,
        .assign_add_wrap,
        .assign_sub_wrap,
        .assign_mul_sat,
        .assign_add_sat,
        .assign_sub_sat,
        => true,
        else => false,
    };
}

/// `text` with its branches calling the probe, numbered from `next.*` on; each branch is written to `branches`.
/// A file that does not parse is left to the compiler, as it is.
pub fn instrument(arena: std.mem.Allocator, text: [:0]const u8, path: []const u8, next: *u32, branches: *std.Io.Writer) ![]const u8 {
    if (off(text)) return text;
    const parsed = try source.parse(arena, text);
    const tree = &parsed.tree;
    if (tree.errors.len != 0) return text;

    const covered = try coveredTokens(arena, parsed);
    var rewrite: Rewrite = .{ .arena = arena, .tree = tree, .path = path, .next = next, .branches = branches };
    for (0..tree.nodes.len) |index| {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
        if (covered[tree.firstToken(node)]) try rewrite.visit(node);
    }

    std.mem.sort(Insert, rewrite.inserts.items, {}, Insert.before);
    var output: std.Io.Writer.Allocating = .init(arena);
    var done: usize = 0;
    for (rewrite.inserts.items) |insert| {
        try output.writer.writeAll(text[done..insert.offset]);
        try output.writer.writeAll(insert.text);
        done = insert.offset;
    }
    try output.writer.writeAll(text[done..]);
    return output.written();
}

/// A `// coverage: off` among the comment lines that open `text` (`source.opening` only reads numbers).
fn off(text: []const u8) bool {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " \t\r");
        if (!std.mem.startsWith(u8, trimmed, "//")) break;
        if (std.mem.eql(u8, trimmed, "// coverage: off")) return true;
    }
    return false;
}

/// `// coverage: off` among the comment lines just above a function, read upwards.
fn offAbove(before: []const u8) bool {
    var lines = std.mem.splitBackwardsScalar(u8, before, '\n');
    _ = lines.next(); // the indentation of the function's own line
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " \t\r");
        if (!std.mem.startsWith(u8, trimmed, "//")) break;
        if (std.mem.eql(u8, trimmed, "// coverage: off")) return true;
    }
    return false;
}

/// The tokens whose branches are measured: those of functions run at run time, out of tests and `comptime`.
fn coveredTokens(arena: std.mem.Allocator, parsed: source.Parsed) ![]bool {
    const tree = &parsed.tree;
    const result = try arena.alloc(bool, tree.tokens.len);
    @memset(result, false);
    for (parsed.functions) |function| {
        const included = !offAbove(function.before) and !returnsType(tree, function.node);
        @memset(result[tree.firstToken(function.node) .. tree.lastToken(function.node) + 1], included);
    }
    for (0..tree.nodes.len) |index| {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
        switch (tree.nodeTag(node)) {
            .test_decl, .@"comptime" => @memset(result[tree.firstToken(node) .. tree.lastToken(node) + 1], false),
            else => {},
        }
    }
    return result;
}

fn returnsType(tree: *const Ast, node: Ast.Node.Index) bool {
    var buffer: [1]Ast.Node.Index = undefined;
    const proto = tree.fullFnProto(&buffer, node).?;
    const returned = proto.ast.return_type.unwrap() orelse return false;
    return tree.nodeTag(returned) == .identifier and std.mem.eql(u8, tree.tokenSlice(tree.nodeMainToken(returned)), "type");
}

fn expectInstrumented(input: [:0]const u8, expected: []const u8, expected_branches: []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var branches: std.Io.Writer.Allocating = .init(arena.allocator());
    var next: u32 = 0;
    const output = try instrument(arena.allocator(), input, "a.zig", &next, &branches.writer);
    try std.testing.expectEqualStrings(expected, output);
    try std.testing.expectEqualStrings(expected_branches, branches.written());
}

test "wraps the conditions of if and while" {
    try expectInstrumented(
        \\fn f(a: bool, b: ?*u8) void {
        \\    if (a) g() else unreachable;
        \\    while (b) |*c| {}
        \\}
    ,
        \\fn f(a: bool, b: ?*u8) void {
        \\    if (@import("coverage_probe").cond(0, a)) g() else unreachable;
        \\    while (@import("coverage_probe").ref(2, &(b)).*) |*c| {}
        \\}
    ,
        "0\t0\ta.zig\t2\tif true\n2\t2\ta.zig\t3\twhile true\n3\t2\ta.zig\t3\twhile false\n",
    );
}

test "nests orelse in the outer node and numbers each prong, inner nodes first" {
    try expectInstrumented(
        \\fn f(a: ?u8, b: ?u8, c: u8) u8 {
        \\    return switch (c) {
        \\        0 => a orelse b orelse 1,
        \\        1 => x = 2,
        \\        else => unreachable,
        \\    };
        \\}
    ,
        \\fn f(a: ?u8, b: ?u8, c: u8) u8 {
        \\    return switch (@import("coverage_probe").operand(4, c)) {
        \\        0 => if (@import("coverage_probe").hit(5)) (@import("coverage_probe").cond(2, @import("coverage_probe").cond(0, a) orelse b) orelse 1) else unreachable,
        \\        1 => { _ = @import("coverage_probe").hit(6); x = 2; },
        \\        else => unreachable,
        \\    };
        \\}
    ,
        "0\t0\ta.zig\t3\torelse value\n1\t0\ta.zig\t3\torelse null\n2\t2\ta.zig\t3\torelse value\n" ++
            "3\t2\ta.zig\t3\torelse null\n5\t4\ta.zig\t3\tswitch prong\n6\t4\ta.zig\t4\tswitch prong\n",
    );
}

test "leaves tests, comptime, type functions and the functions turned off" {
    const input =
        \\fn T(comptime a: bool) type {
        \\    return if (a) u8 else u16;
        \\}
        \\// coverage: off
        \\fn g(a: bool) void {
        \\    if (a) h();
        \\}
        \\fn k() void {
        \\    comptime if (b) h();
        \\}
        \\test {
        \\    if (a) h();
        \\}
    ;
    try expectInstrumented(input, input, "");
}
