//! Build module: fails when a function nests more blocks than the limit; prefer guard clauses.
//! `build.zig` finds it and runs it as `nesting <build.conf> <directory>...`; its limit is `nesting` of that file.
//! The levels are `if`, `while`, `for` and `switch`, expressions included; an `else if` stays on the level of
//! its `if`. A nested function counts on its own.
//! A `// nesting: N` line in the comments above a function raises its limit to N.
const std = @import("std");
const source = @import("build/tools/source.zig");

pub const Function = struct { name: []const u8, line: usize, nesting: u32, allowed: ?u32 };

pub fn main(init: std.process.Init) !void {
    try source.run(init, "nesting", report);
}

fn report(arena: std.mem.Allocator, file: source.File, limit: u32) !usize {
    var failures: usize = 0;
    for (try measure(arena, file.text)) |function| {
        const maximum = function.allowed orelse limit;
        if (function.nesting <= maximum) continue;
        failures += 1;
        std.debug.print("{s}/{s}:{d}: error: '{s}' has nesting depth {d} (limit {d})\n", .{
            file.root, file.path, function.line, function.name, function.nesting, maximum,
        });
    }
    return failures;
}

pub fn measure(arena: std.mem.Allocator, text: [:0]const u8) ![]Function {
    const parsed = try source.parse(arena, text);
    const result = try arena.alloc(Function, parsed.functions.len);
    for (parsed.functions, result) |function, *measured| {
        measured.* = .{
            .name = function.name,
            .line = function.line,
            .nesting = 0,
            .allowed = source.allowance(function.before, "nesting"),
        };
    }

    const flow = @import("build/tools/flow.zig");
    const controls = try flow.controls(arena, parsed);
    for (controls) |control| {
        if (control.handler or control.chained) continue;
        const function = &result[control.function];
        function.nesting = @max(function.nesting, flow.depth(controls, control, false) + 1);
    }
    return result;
}

test "counts the deepest level, apart from else if and nested functions" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try measure(arena.allocator(),
        \\fn outer(a: bool) void {
        \\    if (a) {} else if (a) {} else if (a) {
        \\        while (a) switch (a) {
        \\            else => {},
        \\        };
        \\    }
        \\    const S = struct {
        \\        fn inner() void {
        \\            for (0..1) |_| {}
        \\        }
        \\    };
        \\    _ = S;
        \\}
    );
    try std.testing.expectEqual(3, found[0].nesting);
    try std.testing.expectEqual(1, found[1].nesting);
}
