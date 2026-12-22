//! Build rule: fails when a file imports more modules than the limit.
//! Run by `build.of_file.zig`; its limit is `imports` of `build.conf`.
//! Each module counts once; `std` and `builtin` don't count.
//! A `// imports: N` line in the comments that open a file raises its limit to N.
const std = @import("std");

const group = @import("build/tools/group.zig");
const source = @import("build/tools/source.zig");

pub const Context = u32;
pub const read = group.limit("imports");

pub fn check(unit: *group.Unit, limit: u32) !usize {
    const parsed = try unit.parsed();
    const found = try measureIn(unit.arena, &parsed.tree);
    const maximum = source.opening(unit.text, "imports") orelse limit;
    if (found <= maximum) return 0;
    std.debug.print("{s}/{s}:1: error: file has {d} imports (limit {d})\n", .{ unit.root, unit.path, found, maximum });
    return 1;
}

pub fn measure(arena: std.mem.Allocator, text: [:0]const u8) !usize {
    const tree = try std.zig.Ast.parse(arena, text, .{});
    return measureIn(arena, &tree);
}

fn measureIn(arena: std.mem.Allocator, tree: *const std.zig.Ast) !usize {
    if (tree.errors.len != 0) return 0;
    var result: usize = 0;
    for ((try source.imports(arena, tree)).keys()) |name| {
        if (!std.mem.eql(u8, name, "std") and !std.mem.eql(u8, name, "builtin")) result += 1;
    }
    return result;
}

test "counts each module once, without the standard ones" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text =
        \\const std = @import("std");
        \\const a = @import("a.zig");
        \\const b = @import("a.zig").b;
        \\const c = @import("c.zig");
    ;
    try std.testing.expectEqual(2, try measure(arena.allocator(), text));
}
