//! Build rule: fails when a function's cognitive complexity is above the limit.
//! Run by `build.of_complexity.zig`; its limit is `cognitive` of `build.conf`.
//! Each `if`, `while`, `for`, `switch` and `catch` with a block adds 1 plus the number of those it is nested in.
//! Each `else` and `else if` adds 1, and so does each run of the same `and` or `or`. `switch` prongs, `orelse`
//! and a `catch` that only gives a value or returns add nothing. A nested function counts on its own.
//! A `// cognitive: N` line in the comments above a function raises its limit to N.
const std = @import("std");
const Ast = std.zig.Ast;

const flow = @import("build/tools/flow.zig");
const group = @import("build/tools/group.zig");
const source = @import("build/tools/source.zig");

/// The complexity of a function; `allowed` is the limit in the comments above it, null when they give none.
pub const Function = struct { name: []const u8, line: usize, complexity: u32, allowed: ?u32 };

pub const Context = u32;
pub const read = group.limit("cognitive");

pub fn check(unit: *group.Unit, limit: u32) !usize {
    var failures: usize = 0;
    for (try measureIn(unit.arena, try unit.parsed(), try unit.controls())) |function| {
        const maximum = function.allowed orelse limit;
        if (function.complexity <= maximum) continue;
        failures += 1;
        std.debug.print("{s}/{s}:{d}: error: '{s}' has cognitive complexity {d} (limit {d})\n", .{
            unit.root, unit.path, function.line, function.name, function.complexity, maximum,
        });
    }
    return failures;
}

pub fn measure(arena: std.mem.Allocator, text: [:0]const u8) ![]Function {
    const parsed = try source.parse(arena, text);
    return measureIn(arena, parsed, try flow.controls(arena, parsed));
}

fn measureIn(arena: std.mem.Allocator, parsed: source.Parsed, controls: []const flow.Control) ![]Function {
    const result = try arena.alloc(Function, parsed.functions.len);
    for (parsed.functions, result) |function, *measured| {
        measured.* = .{
            .name = function.name,
            .line = function.line,
            .complexity = 0,
            .allowed = source.allowance(function.before, "cognitive"),
        };
    }

    for (controls) |control| {
        const added: u32 = if (control.chained) 1 else 1 + flow.depth(controls, control, true);
        result[control.function].complexity += added + @intFromBool(control.plain_else);
    }
    addOperators(parsed, result);
    return result;
}

/// One for each `and` or `or` that doesn't continue the same operator.
fn addOperators(parsed: source.Parsed, result: []Function) void {
    if (result.len == 0) return;
    const tree = &parsed.tree;
    for (0..tree.nodes.len) |index| {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
        const tag = tree.nodeTag(node);
        if (tag != .bool_and and tag != .bool_or) continue;
        const function = parsed.owners[tree.nodeMainToken(node)] orelse continue;
        result[function].complexity +%= 1;
        // The operands of the same operator were counted as runs of their own.
        const operands = tree.nodeData(node).node_and_node;
        for ([_]Ast.Node.Index{ operands[0], operands[1] }) |operand| {
            if (tree.nodeTag(operand) == tag) result[function].complexity -%= 1;
        }
    }
}

test "adds the nesting, the elses and the runs of operators" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try measure(arena.allocator(),
        \\fn f(a: bool, b: ?u8) !void {
        \\    if (a and a and a or a) { // 1 + 2
        \\        for (0..1) |_| { // 2
        \\            while (a) {} // 3
        \\        }
        \\    } else if (a) {} else {} // 1 + 1
        \\    switch (b orelse 0) { // 1
        \\        0, 1 => {},
        \\        else => {},
        \\    }
        \\    _ = g() catch return;
        \\    g() catch { // 1
        \\        if (a) {} // 2
        \\    };
        \\}
    );
    try std.testing.expectEqual(14, found[0].complexity);
}
