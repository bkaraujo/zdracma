//! Build rule: fails when a function has more lines of code than the limit.
//! Run by `build.of_function.zig`; its limit is `function_length` of `build.conf`.
//! Lines of code are the ones with code from the signature to the closing brace: blank and comment lines
//! don't count. A nested function counts on its own.
//! A `// function_length: N` line in the comments above a function raises its limit to N.
const std = @import("std");

const group = @import("build/tools/group.zig");
const source = @import("build/tools/source.zig");

/// The lines of code of a function; `allowed` is the limit in the comments above it, null when they give none.
pub const Function = struct { name: []const u8, line: usize, length: u32, allowed: ?u32 };

pub const Context = u32;
pub const read = group.limit("function_length");

pub fn check(unit: *group.Unit, limit: u32) !usize {
    var failures: usize = 0;
    for (try measureIn(unit.arena, try unit.parsed(), unit.text)) |function| {
        const maximum = function.allowed orelse limit;
        if (function.length <= maximum) continue;
        failures += 1;
        std.debug.print("{s}/{s}:{d}: error: '{s}' has {d} lines of code (limit {d})\n", .{
            unit.root, unit.path, function.line, function.name, function.length, maximum,
        });
    }
    return failures;
}

pub fn measure(arena: std.mem.Allocator, text: [:0]const u8) ![]Function {
    return measureIn(arena, try source.parse(arena, text), text);
}

fn measureIn(arena: std.mem.Allocator, parsed: source.Parsed, text: []const u8) ![]Function {
    const result = try arena.alloc(Function, parsed.functions.len);
    for (parsed.functions, result) |function, *measured| {
        measured.* = .{
            .name = function.name,
            .line = function.line,
            .length = 0,
            .allowed = source.allowance(function.before, "function_length"),
        };
    }

    // The last line counted of each function; no line is 0.
    const counted = try arena.alloc(usize, result.len);
    @memset(counted, 0);
    var line: usize = 1;
    var offset: usize = 0;
    for (parsed.owners, 0..) |owner, index| {
        const token: std.zig.Ast.TokenIndex = @intCast(index);
        const start = parsed.tree.tokenStart(token);
        line += std.mem.countScalar(u8, text[offset..start], '\n');
        offset = start;
        const function = owner orelse continue;
        if (parsed.tree.tokenTag(token) == .doc_comment or counted[function] == line) continue;
        counted[function] = line;
        result[function].length += 1;
    }
    return result;
}

test "counts lines of code, apart from comments and nested functions" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try measure(arena.allocator(),
        \\// function_length: 90
        \\fn outer() void {
        \\    // comment
        \\
        \\    const S = struct {
        \\        /// Doc.
        \\        fn inner() void {
        \\            _ = 0;
        \\        }
        \\    };
        \\    _ = S;
        \\}
    );
    try std.testing.expectEqual(2, found.len);
    try std.testing.expectEqual(5, found[0].length);
    try std.testing.expectEqual(90, found[0].allowed);
    try std.testing.expectEqual(3, found[1].length);
    try std.testing.expectEqual(null, found[1].allowed);
}
