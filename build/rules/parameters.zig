//! Build rule: fails when a function has more parameters than the limit; group them in a struct.
//! Run by `build.of_function.zig`; its limit is `parameters` of `build.conf`.
//! Every parameter counts, `self` and `comptime` ones included. Only functions with a body are checked, so
//! the `extern` declarations of C libraries are not.
//! A `// parameters: N` line in the comments above a function raises its limit to N.
const std = @import("std");

const group = @import("build/tools/group.zig");
const source = @import("build/tools/source.zig");

/// The parameters of a function; `allowed` is the limit in the comments above it, null when they give none.
pub const Function = struct { name: []const u8, line: usize, parameters: u32, allowed: ?u32 };

pub const Context = u32;
pub const read = group.limit("parameters");

pub fn check(unit: *group.Unit, limit: u32) !usize {
    var failures: usize = 0;
    for (try measureIn(unit.arena, try unit.parsed())) |function| {
        const maximum = function.allowed orelse limit;
        if (function.parameters <= maximum) continue;
        failures += 1;
        std.debug.print("{s}/{s}:{d}: error: '{s}' has {d} parameters (limit {d})\n", .{
            unit.root, unit.path, function.line, function.name, function.parameters, maximum,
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
        var buffer: [1]std.zig.Ast.Node.Index = undefined;
        const proto = parsed.tree.fullFnProto(&buffer, function.node).?;
        var count: u32 = 0;
        var items = proto.iterate(&parsed.tree);
        while (items.next()) |_| count += 1;
        measured.* = .{
            .name = function.name,
            .line = function.line,
            .parameters = count,
            .allowed = source.allowance(function.before, "parameters"),
        };
    }
    return result;
}

test "counts the parameters of the functions with a body" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try measure(arena.allocator(),
        \\extern fn c(a: u8, b: u8) void;
        \\// parameters: 7
        \\fn f(self: *@This(), comptime T: type, value: anytype, _: *const fn (u8, u8) void) void {}
        \\fn g() void {}
    );
    try std.testing.expectEqual(2, found.len);
    try std.testing.expectEqual(4, found[0].parameters);
    try std.testing.expectEqual(7, found[0].allowed);
    try std.testing.expectEqual(0, found[1].parameters);
}
