//! Build rule: the business limits, read from their declarations in the code (`domain/shared/limit.zig`):
//! `pub const <name> = Limit.of(.{ .id = "...", .min = N, .max = N });`. It fails when:
//! - a limit is declared out of `limit_home`, or with something other than literals;
//! - two limits have the same id or the same name;
//! - a file of `limit_home` has a `const` named as a limit (`min`, `max`, `*_min`, `*_max`) set to a number;
//! - no code of `limit_home` applies it (`<name>.holds`, `.under` or `.over`);
//! - the table of `limit_doc` and the declarations differ, either way.
//! A project without `limit_home` is not looked at. There is no comment that allows an exception.
//! Run by `build.of_business.zig`.
const std = @import("std");
const Ast = std.zig.Ast;

const conf = @import("build/tools/conf.zig");
const group = @import("build/tools/group.zig");

/// A limit read from its declaration; a null `min` or `max` is no bound, and `at` is where it is, for the errors.
pub const Declared = struct { name: []const u8, id: []const u8, min: ?u64, max: ?u64, at: []const u8 };

/// What `check` gathers from the files for `finish`: the limits declared and the names of the ones applied. `home` and
/// `doc` are `limit_home` and `limit_doc`, empty when not set; `io` is null until a file is looked at.
const State = struct {
    arena: std.mem.Allocator,
    io: ?std.Io = null,
    home: []const u8,
    doc: []const u8,
    declared: std.ArrayList(Declared) = .empty,
    applied: std.StringHashMapUnmanaged(void) = .empty,
};

/// Shared by every file of the project, since a limit may be declared in one and applied in another.
pub const Context = *State;

pub fn read(arena: std.mem.Allocator, settings: conf.Conf) !Context {
    const state = try arena.create(State);
    const homes = try settings.texts(arena, "limit_home");
    const docs = try settings.texts(arena, "limit_doc");
    state.* = .{ .arena = arena, .home = if (homes.len == 0) "" else homes[0], .doc = if (docs.len == 0) "" else docs[0] };
    return state;
}

pub fn check(unit: *group.Unit, state: Context) !usize {
    if (state.home.len == 0) return 0;
    const tree = (try unit.parsed()).tree;
    if (tree.errors.len != 0) return 0;
    state.io = unit.io;

    const paths = @import("build/tools/unit_path.zig");
    const path = try std.fmt.allocPrint(state.arena, "{s}/{s}", .{ paths.projectOf(unit.root), unit.path });
    const home = paths.matches(state.home, path);
    if (home) try applications(state, &tree);

    var failures: usize = 0;
    for (tree.rootDecls()) |node| {
        const variable = tree.fullVarDecl(node) orelse continue;
        const value = variable.ast.init_node.unwrap() orelse continue;
        const name_token = variable.ast.mut_token + 1;
        const name = tree.tokenSlice(name_token);
        const line = tree.tokenLocation(0, name_token).line + 1;
        if (isLimit(&tree, value)) {
            const found: ?Declared = if (home) try declaration(state.arena, &tree, value) else null;
            var kept = found orelse {
                failures += 1;
                const problem = if (home) "takes `id`, `min` and `max` as literals" else "is declared out of `limit_home`";
                std.debug.print("{s}/{s}:{d}: error: limit '{s}' {s}\n", .{ unit.root, unit.path, line, name, problem });
                continue;
            };
            kept.name = try state.arena.dupe(u8, name);
            kept.at = try std.fmt.allocPrint(state.arena, "{s}/{s}:{d}", .{ unit.root, unit.path, line });
            try state.declared.append(state.arena, kept);
        } else if (home and namedAsLimit(name) and tree.nodeTag(value) == .number_literal) {
            failures += 1;
            std.debug.print("{s}/{s}:{d}: error: limit '{s}' is a bare number: declare it with `Limit.of`\n", .{ unit.root, unit.path, line, name });
        }
    }
    return failures;
}

pub fn finish(state: Context) !usize {
    if (state.home.len == 0) return 0;
    var failures: usize = 0;
    for (state.declared.items, 0..) |one, index| {
        for (state.declared.items[0..index]) |other| {
            if (!std.mem.eql(u8, one.id, other.id) and !std.mem.eql(u8, one.name, other.name)) continue;
            failures += 1;
            std.debug.print("{s}: error: limit '{s}' repeats the id or the name of {s}\n", .{ one.at, one.name, other.at });
        }
        if (state.applied.contains(one.name)) continue;
        failures += 1;
        std.debug.print("{s}: error: no rule applies the limit '{s}' (`{s}.holds`, `.under` or `.over`)\n", .{ one.at, one.id, one.name });
    }
    const io = state.io orelse return failures;
    const text = try std.Io.Dir.cwd().readFileAlloc(io, state.doc, state.arena, .unlimited);
    for (try differences(state.arena, state.declared.items, text)) |problem| {
        failures += 1;
        std.debug.print("{s}: error: {s}\n", .{ state.doc, problem });
    }
    return failures;
}

/// The names with a `.holds`, `.under` or `.over` after them, out of the tests.
fn applications(state: *State, tree: *const Ast) !void {
    const tested = try @import("build/tools/source.zig").testTokens(state.arena, tree);
    for (2..tree.tokens.len) |at| {
        const index: Ast.TokenIndex = @intCast(at);
        if (tree.tokenTag(index) != .identifier or tested[index] or tree.tokenTag(index - 1) != .period) continue;
        if (tree.tokenTag(index - 2) != .identifier) continue;
        const method = tree.tokenSlice(index);
        for ([_][]const u8{ "holds", "under", "over" }) |known| {
            if (std.mem.eql(u8, method, known)) try state.applied.put(state.arena, try state.arena.dupe(u8, tree.tokenSlice(index - 2)), {});
        }
    }
}

/// Whether `value` is a call of `Limit.of`.
fn isLimit(tree: *const Ast, value: Ast.Node.Index) bool {
    var buffer: [1]Ast.Node.Index = undefined;
    const call = tree.fullCall(&buffer, value) orelse return false;
    const called = tree.getNodeSource(call.ast.fn_expr);
    return std.mem.eql(u8, called, "Limit.of") or std.mem.endsWith(u8, called, ".Limit.of");
}

/// The fields of the struct given to `Limit.of`; null when one is not a literal or `id` is missing.
fn declaration(arena: std.mem.Allocator, tree: *const Ast, value: Ast.Node.Index) !?Declared {
    var call_buffer: [1]Ast.Node.Index = undefined;
    const call = tree.fullCall(&call_buffer, value).?;
    if (call.ast.params.len != 1) return null;
    var buffer: [2]Ast.Node.Index = undefined;
    const spec = tree.fullStructInit(&buffer, call.ast.params[0]) orelse return null;
    var result: Declared = .{ .name = "", .id = "", .min = null, .max = null, .at = "" };
    for (spec.ast.fields) |field| {
        const name = tree.tokenSlice(tree.firstToken(field) - 2);
        const text = tree.getNodeSource(field);
        if (std.mem.eql(u8, name, "id")) {
            if (tree.nodeTag(field) != .string_literal) return null;
            result.id = try arena.dupe(u8, text[1 .. text.len - 1]);
            continue;
        }
        if (tree.nodeTag(field) != .number_literal) return null;
        const number = std.fmt.parseInt(u64, text, 0) catch return null;
        if (std.mem.eql(u8, name, "min")) result.min = number else result.max = number;
    }
    return if (result.id.len == 0) null else result;
}

fn namedAsLimit(name: []const u8) bool {
    for ([_][]const u8{ "min", "max" }) |end| {
        if (std.mem.eql(u8, name, end)) return true;
        if (name.len > end.len and std.mem.endsWith(u8, name, end) and name[name.len - end.len - 1] == '_') return true;
    }
    return false;
}

/// What the rows `| `id` | min | max |` of `text` and the declarations don't say alike; `-` is no bound.
pub fn differences(arena: std.mem.Allocator, declared: []const Declared, text: []const u8) ![]const []const u8 {
    var result: std.ArrayList([]const u8) = .empty;
    const rows = try arena.alloc(bool, declared.len);
    @memset(rows, false);
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "| `")) continue;
        var cells = std.mem.splitScalar(u8, line[1..], '|');
        const id = std.mem.trim(u8, cells.first(), " `");
        const min = std.mem.trim(u8, cells.next() orelse "", " ");
        const max = std.mem.trim(u8, cells.next() orelse "", " ");
        for (declared, rows) |one, *row| {
            if (!std.mem.eql(u8, one.id, id)) continue;
            row.* = true;
            if (same(min, one.min) and same(max, one.max)) break;
            try result.append(arena, try std.fmt.allocPrint(arena, "the row of '{s}' differs from its declaration at {s}", .{ id, one.at }));
            break;
        } else try result.append(arena, try std.fmt.allocPrint(arena, "'{s}' is listed and not declared", .{id}));
    }
    for (declared, rows) |one, row| {
        if (row) continue;
        try result.append(arena, try std.fmt.allocPrint(arena, "'{s}', declared at {s}, has no row", .{ one.id, one.at }));
    }
    return result.items;
}

fn same(cell: []const u8, number: ?u64) bool {
    const value = number orelse return std.mem.eql(u8, cell, "-");
    return value == std.fmt.parseInt(u64, cell, 10) catch return false;
}

test "reads the declarations and refuses the bare number" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const tree = try Ast.parse(a,
        \\pub const size = Limit.of(.{ .id = "a.size", .min = 2, .max = 10_000 });
        \\pub const other = Limit.of(.{ .id = "a.other", .max = size });
    , .{});
    const decls = tree.rootDecls();
    const first = tree.fullVarDecl(decls[0]).?.ast.init_node.unwrap().?;
    try std.testing.expect(isLimit(&tree, first));
    const found = (try declaration(a, &tree, first)).?;
    try std.testing.expectEqualStrings("a.size", found.id);
    try std.testing.expectEqual(2, found.min.?);
    try std.testing.expectEqual(10_000, found.max.?);
    try std.testing.expectEqual(null, try declaration(a, &tree, tree.fullVarDecl(decls[1]).?.ast.init_node.unwrap().?));
    try std.testing.expect(namedAsLimit("name_max") and namedAsLimit("max") and !namedAsLimit("climax"));
}

test "tells where the document and the code differ" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const declared = [_]Declared{
        .{ .name = "a", .id = "a", .min = 2, .max = null, .at = "x:1" },
        .{ .name = "b", .id = "b", .min = null, .max = 9, .at = "x:2" },
    };
    try std.testing.expectEqual(0, (try differences(arena.allocator(), &declared, "| `a` | 2 | - |\n| `b` | - | 9 |\n")).len);
    try std.testing.expectEqual(3, (try differences(arena.allocator(), &declared, "| `a` | 3 | - |\n| `c` | - | 9 |\n")).len);
}
