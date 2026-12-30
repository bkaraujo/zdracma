//! Build rule: fails when a function makes a fallible allocation after another with no `errdefer` or `defer`
//! between them, which leaks the first one if the second fails.
//! Run by `build.of_correctness.zig`; its limit, of unprotected allocations by function, is `errdefer` of `build.conf`.
//! The allocations are the `try` of `alloc`, `create`, `dupe` and the like; the ones through an arena don't count:
//! an allocator with `arena` in its name or listed in the `arenas` lines of the file. It reads the code in order,
//! not by branch.
//! A `// errdefer: N` line in the comments above a function raises its limit to N.
const std = @import("std");
const Ast = std.zig.Ast;

const conf = @import("build/tools/conf.zig");
const group = @import("build/tools/group.zig");
const source = @import("build/tools/source.zig");

/// A function and its unprotected allocations; `allowed` is the limit in the comments above it, null if they give none.
pub const Function = struct { name: []const u8, line: usize, unprotected: u32, allowed: ?u32 };

/// `arenas` are the lines with the names, separated by spaces, of the allocators that are arenas.
pub const Context = struct { limit: u32, arenas: []const []const u8 };

/// The functions whose result must be freed; a `try` of any other is not an allocation here.
const allocations = std.StaticStringMap(void).initComptime(.{
    .{"alloc"},        .{"alignedAlloc"},       .{"allocSentinel"}, .{"create"},
    .{"dupe"},         .{"dupeZ"},              .{"dupeSentinel"},  .{"allocPrint"},
    .{"toOwnedSlice"}, .{"allocPrintSentinel"},
});

pub fn read(arena: std.mem.Allocator, settings: conf.Conf) !Context {
    return .{ .limit = settings.number("errdefer"), .arenas = try settings.texts(arena, "arenas") };
}

pub fn check(unit: *group.Unit, context: Context) !usize {
    var failures: usize = 0;
    for (try measureIn(unit.arena, try unit.parsed(), context.arenas)) |function| {
        const maximum = function.allowed orelse context.limit;
        if (function.unprotected <= maximum) continue;
        failures += 1;
        std.debug.print("{s}/{s}:{d}: error: '{s}' has {d} allocations without errdefer (limit {d})\n", .{
            unit.root, unit.path, function.line, function.name, function.unprotected, maximum,
        });
    }
    return failures;
}

pub fn measure(arena: std.mem.Allocator, text: [:0]const u8, arenas: []const []const u8) ![]Function {
    return measureIn(arena, try source.parse(arena, text), arenas);
}

fn measureIn(arena: std.mem.Allocator, parsed: source.Parsed, arenas: []const []const u8) ![]Function {
    const result = try arena.alloc(Function, parsed.functions.len);
    for (parsed.functions, result) |function, *measured| {
        measured.* = .{
            .name = function.name,
            .line = function.line,
            .unprotected = 0,
            .allowed = source.allowance(function.before, "errdefer"),
        };
    }

    const pending = try arena.alloc(bool, result.len);
    @memset(pending, false);
    for (parsed.owners, 0..) |owner, index| {
        const function = owner orelse continue;
        const token: Ast.TokenIndex = @intCast(index);
        switch (parsed.tree.tokenTag(token)) {
            .keyword_errdefer, .keyword_defer => pending[function] = false,
            .keyword_try => if (allocates(&parsed.tree, token + 1, arenas)) {
                if (pending[function]) result[function].unprotected += 1;
                pending[function] = true;
            },
            else => {},
        }
    }
    return result;
}

/// Whether the call starting at `first` is an allocation that must be freed.
fn allocates(tree: *const Ast, first: Ast.TokenIndex, arenas: []const []const u8) bool {
    var token = first;
    var name: []const u8 = "";
    var in_arena = false;
    while (token < tree.tokens.len) : (token += 1) {
        switch (tree.tokenTag(token)) {
            .identifier => {
                name = tree.tokenSlice(token);
                in_arena = in_arena or isArena(name, arenas);
            },
            .period => {},
            else => break,
        }
    }
    if (tree.tokenTag(token) != .l_paren or !allocations.has(name)) return false;
    // `std.fmt.allocPrint(arena, ...)` names the allocator in the first argument.
    while (token < tree.tokens.len) : (token += 1) {
        const tag = tree.tokenTag(token);
        if (tag == .comma or tag == .r_paren) break;
        if (tag == .identifier) in_arena = in_arena or isArena(tree.tokenSlice(token), arenas);
    }
    return !in_arena;
}

/// Each line of `arenas` has names separated by spaces.
fn isArena(name: []const u8, arenas: []const []const u8) bool {
    if (std.mem.indexOf(u8, name, "arena") != null) return true;
    for (arenas) |line| {
        var items = std.mem.tokenizeScalar(u8, line, ' ');
        while (items.next()) |item| {
            if (std.mem.eql(u8, item, name)) return true;
        }
    }
    return false;
}

test "counts the allocations that follow another without errdefer" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try measure(arena.allocator(),
        \\fn leaks(gpa: A) !void {
        \\    const a = try gpa.alloc(u8, 1);
        \\    const b = try std.fmt.allocPrint(gpa, "", .{});
        \\}
        \\fn safe(gpa: A) !void {
        \\    const a = try gpa.dupe(u8, "");
        \\    errdefer gpa.free(a);
        \\    const b = try self.gpa.create(u8);
        \\}
        \\fn scoped(arena: A, a: A) !void {
        \\    const c = try a.dupe(u8, "");
        \\    const d = try arena.dupe(u8, "");
        \\    const b = try std.fmt.allocPrint(self.arena, "", .{});
        \\}
    , &.{"a b"});
    try std.testing.expectEqual(1, found[0].unprotected);
    try std.testing.expectEqual(0, found[1].unprotected);
    try std.testing.expectEqual(0, found[2].unprotected);
}
