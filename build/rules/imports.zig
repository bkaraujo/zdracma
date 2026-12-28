//! Build rule: fails when a file imports more modules than the limit.
//! Run by `build.of_file.zig`; its limit is `imports` of `build.conf`.
//! Each module counts once; `std` and `builtin` don't count, nor does an `@import` inside the body of a function or of
//! a `test`: only what the file imports at its top level (the types of fields and signatures included).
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
    const inner = try source.bodyTokens(arena, tree);
    var found: std.array_hash_map.String(void) = .empty;
    for (inner, 0..) |inside, index| {
        const token: std.zig.Ast.TokenIndex = @intCast(index);
        if (inside or !source.isImport(tree, token)) continue;
        const name = source.importName(tree, token);
        if (std.mem.eql(u8, name, "std") or std.mem.eql(u8, name, "builtin")) continue;
        try found.put(arena, name, {});
    }
    return found.count();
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

test "leaves out what is imported inside a function or a test" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text =
        \\const a = @import("a.zig");
        \\const S = struct {
        \\    field: @import("field.zig").T,
        \\    fn method(_: @import("signature.zig").T) void {
        \\        const b = @import("b.zig");
        \\        _ = b;
        \\    }
        \\};
        \\fn f() void {
        \\    _ = @import("a.zig");
        \\    _ = @import("c.zig");
        \\}
        \\test {
        \\    _ = @import("d.zig");
        \\}
    ;
    try std.testing.expectEqual(3, try measure(arena.allocator(), text));
}
