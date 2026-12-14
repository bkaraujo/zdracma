//! What the checks of this directory share: reading the sources, finding their functions and the
//! `// <key>: N` comments that raise a limit.
const std = @import("std");
const conf = @import("build/tools/conf.zig");
const Ast = std.zig.Ast;

pub const File = struct { root: []const u8, path: []const u8, text: [:0]const u8 };

/// The `main` of a check run as `<name> <build.conf> <directory>...`: calls `report` with every `.zig` file and
/// the number set for `key` in the settings of its directory. `report` prints its errors and returns how many;
/// any of them fails the check.
pub fn run(init: std.process.Init, comptime key: []const u8, report: fn (std.mem.Allocator, File, u32) anyerror!usize) !void {
    const limit = struct {
        fn of(_: std.mem.Allocator, settings: conf.Conf) !u32 {
            return settings.number(key);
        }
    };
    try configured(init, u32, limit.of, report);
}

/// `run` for a check whose parameter, `Context`, is not a number: `read` takes it from the settings of each directory.
pub fn configured(
    init: std.process.Init,
    comptime Context: type,
    read: fn (std.mem.Allocator, conf.Conf) anyerror!Context,
    report: fn (std.mem.Allocator, File, Context) anyerror!usize,
) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 3) std.process.fatal("usage: {s} <build.conf> <directory>...", .{args[0]});

    var failures: usize = 0;
    for (args[2..]) |root| {
        const context = try read(arena, try conf.load(init.io, arena, args[1], root));
        failures += try walkRoot(init, root, context, report);
    }
    if (failures != 0) std.process.exit(1);
}

/// `run` for a check that reads no settings.
pub fn walk(init: std.process.Init, context: anytype, report: fn (std.mem.Allocator, File, @TypeOf(context)) anyerror!usize) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    var failures: usize = 0;
    for (args[2..]) |root| failures += try walkRoot(init, root, context, report);
    if (failures != 0) std.process.exit(1);
}

fn walkRoot(
    init: std.process.Init,
    root: []const u8,
    context: anytype,
    report: fn (std.mem.Allocator, File, @TypeOf(context)) anyerror!usize,
) !usize {
    const arena = init.arena.allocator();
    const io = init.io;
    var dir = try std.Io.Dir.cwd().openDir(io, root, .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(arena);
    defer walker.deinit();

    var failures: usize = 0;
    while (try walker.next(io)) |item| {
        if (item.kind != .file or !std.mem.endsWith(u8, item.path, ".zig")) continue;
        const text = try dir.readFileAllocOptions(io, item.path, arena, .unlimited, .of(u8), 0);
        failures += try report(arena, .{ .root = root, .path = item.path, .text = text }, context);
    }
    return failures;
}

/// `before` is the source up to the function, where its comments are.
pub const Function = struct { name: []const u8, line: usize, node: Ast.Node.Index, before: []const u8 };

/// `owners` has, for each token of `tree`, the index in `functions` of the innermost one that contains it.
pub const Parsed = struct { tree: Ast, functions: []const Function, owners: []const ?usize };

/// The functions with a body of `text`. Files that don't parse have none: they are left to the compiler.
pub fn parse(arena: std.mem.Allocator, text: [:0]const u8) !Parsed {
    const tree = try Ast.parse(arena, text, .{});
    if (tree.errors.len != 0) return .{ .tree = tree, .functions = &.{}, .owners = &.{} };

    var nodes: std.ArrayList(Ast.Node.Index) = .empty;
    for (0..tree.nodes.len) |index| {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
        if (tree.nodeTag(node) == .fn_decl) try nodes.append(arena, node);
    }
    // Outer functions first, so the nested ones take their tokens back.
    std.mem.sort(Ast.Node.Index, nodes.items, &tree, startsBefore);

    const functions = try arena.alloc(Function, nodes.items.len);
    const owners = try arena.alloc(?usize, tree.tokens.len);
    @memset(owners, null);
    for (nodes.items, functions, 0..) |node, *function, index| {
        var buffer: [1]Ast.Node.Index = undefined;
        const proto = tree.fullFnProto(&buffer, node).?;
        const first = tree.firstToken(node);
        @memset(owners[first .. tree.lastToken(node) + 1], index);
        function.* = .{
            .name = tree.tokenSlice(proto.name_token.?),
            .line = tree.tokenLocation(0, first).line + 1,
            .node = node,
            .before = text[0..tree.tokenStart(first)],
        };
    }
    return .{ .tree = tree, .functions = functions, .owners = owners };
}

fn startsBefore(tree: *const Ast, left: Ast.Node.Index, right: Ast.Node.Index) bool {
    return tree.firstToken(left) < tree.firstToken(right);
}

/// The `// <key>: N` among the comment lines that end `before`.
pub fn allowance(before: []const u8, comptime key: []const u8) ?u32 {
    var lines = std.mem.splitBackwardsScalar(u8, before, '\n');
    _ = lines.next(); // the indentation of the function's own line
    while (lines.next()) |line| {
        const text = std.mem.trim(u8, line, " \t\r");
        if (!std.mem.startsWith(u8, text, "//")) break;
        if (raised(text, key)) |number| return number;
    }
    return null;
}

/// The `// <key>: N` among the comment lines that open a file.
pub fn opening(text: []const u8, comptime key: []const u8) ?u32 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "//")) break;
        if (raised(line, key)) |number| return number;
    }
    return null;
}

/// The module names of the `@import`s of `tree`, each once, with the line of the first.
pub fn imports(arena: std.mem.Allocator, tree: *const Ast) !std.array_hash_map.String(usize) {
    var result: std.array_hash_map.String(usize) = .empty;
    for (0..tree.tokens.len) |index| {
        const token: Ast.TokenIndex = @intCast(index);
        if (tree.tokenTag(token) != .builtin or !std.mem.eql(u8, tree.tokenSlice(token), "@import")) continue;
        const name = std.mem.trim(u8, tree.tokenSlice(token + 2), "\"");
        const entry = try result.getOrPut(arena, name);
        if (!entry.found_existing) entry.value_ptr.* = tree.tokenLocation(0, token).line + 1;
    }
    return result;
}

/// The N of a `// <key>: N` line.
pub fn raised(line: []const u8, comptime key: []const u8) ?u32 {
    const marker = "// " ++ key ++ ":";
    if (!std.mem.startsWith(u8, line, marker)) return null;
    return std.fmt.parseInt(u32, std.mem.trim(u8, line[marker.len..], " \r"), 10) catch null;
}

test "finds the functions, their tokens and the allowance" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const parsed = try parse(arena.allocator(),
        \\// size: 20
        \\/// Doc.
        \\fn outer() void {
        \\    const S = struct {
        \\        fn inner() void {}
        \\    };
        \\}
    );
    try std.testing.expectEqual(2, parsed.functions.len);
    try std.testing.expectEqualStrings("outer", parsed.functions[0].name);
    try std.testing.expectEqual(3, parsed.functions[0].line);
    try std.testing.expectEqual(20, allowance(parsed.functions[0].before, "size"));
    try std.testing.expectEqualStrings("inner", parsed.functions[1].name);
    try std.testing.expectEqual(null, allowance(parsed.functions[1].before, "size"));
    try std.testing.expectEqual(1, parsed.owners[parsed.tree.firstToken(parsed.functions[1].node)]);
}
