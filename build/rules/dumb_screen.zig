//! Build rule: a screen shows and asks, it does not decide (`docs/PADROES.md`, "Tela burra"). In the files of `screen`:
//! - a function that reads a number typed (`parseInt`, `parseFloat`) does not compare it with a number other than 0 and
//!   1: the bound is a `Limit` of the domain;
//! - no sum nor difference of money (`.plus(`, `.minus(`): the use case hands the total.
//! What breaks it today is counted per file in `screen_debt = <file> <count>`: more fails, and fewer too, so the number
//! only goes down. There is no comment that allows an exception. Run by `build.of_business.zig`.
const std = @import("std");
const Ast = std.zig.Ast;

const conf = @import("build/tools/conf.zig");
const group = @import("build/tools/group.zig");

/// A `screen_debt` line; `seen` once the file it names was checked as a screen.
const Debt = struct { file: []const u8, count: usize, seen: bool = false };

/// What goes on over the files; `read` once one of them was a screen, or else `finish` has no debts to look at.
const State = struct { screens: []const []const u8, debts: []Debt, read: bool = false };

/// Shared by every file: `check` marks in it what `finish` reads.
pub const Context = *State;

/// A decision taken by the screen: `line` counts from 1 and `what` is the message of the error.
pub const Found = struct { line: usize, what: []const u8 };

pub fn read(arena: std.mem.Allocator, settings: conf.Conf) !Context {
    const lines = try settings.texts(arena, "screen_debt");
    const debts = try arena.alloc(Debt, lines.len);
    for (lines, debts) |line, *debt| {
        var parts = std.mem.tokenizeScalar(u8, line, ' ');
        const file = parts.next() orelse "";
        const count = std.fmt.parseInt(usize, parts.next() orelse "", 10) catch
            std.process.fatal("{s}: 'screen_debt = {s}': expected '<file> <count>'", .{ settings.file("screen_debt"), line });
        debt.* = .{ .file = file, .count = count };
    }
    const state = try arena.create(State);
    state.* = .{ .screens = try settings.texts(arena, "screen"), .debts = debts };
    return state;
}

pub fn check(unit: *group.Unit, state: Context) !usize {
    const paths = @import("build/tools/unit_path.zig");
    const path = try std.fmt.allocPrint(unit.arena, "{s}/{s}", .{ paths.projectOf(unit.root), unit.path });
    for (state.screens) |screens| {
        if (paths.matches(screens, path)) break;
    } else return 0;
    state.read = true;
    const parsed = try unit.parsed();
    if (parsed.tree.errors.len != 0) return 0;
    const found = try find(unit.arena, &parsed.tree, parsed.functions.len, parsed.owners);
    var allowed: usize = 0;
    for (state.debts) |*debt| {
        if (!std.mem.eql(u8, debt.file, path)) continue;
        debt.seen = true;
        allowed = debt.count;
    }
    if (found.len == allowed) return 0;
    for (found) |one| std.debug.print("{s}/{s}:{d}: error: {s}\n", .{ unit.root, unit.path, one.line, one.what });
    std.debug.print("{s}/{s}: error: {d} in the screen, `screen_debt` of build.conf says {d}\n", .{ unit.root, unit.path, found.len, allowed });
    return 1;
}

pub fn finish(state: Context) !usize {
    if (!state.read) return 0;
    var failures: usize = 0;
    for (state.debts) |debt| {
        if (debt.seen) continue;
        failures += 1;
        std.debug.print("error: `screen_debt` of build.conf names '{s}', which is not a screen\n", .{debt.file});
    }
    return failures;
}

pub fn find(arena: std.mem.Allocator, tree: *const Ast, functions: usize, owners: []const ?usize) ![]const Found {
    const tested = try @import("build/tools/source.zig").testTokens(arena, tree);
    const reads = try arena.alloc(bool, functions);
    @memset(reads, false);
    for (0..tree.tokens.len) |at| {
        const index: Ast.TokenIndex = @intCast(at);
        if (tree.tokenTag(index) != .identifier) continue;
        const name = tree.tokenSlice(index);
        if (!std.mem.eql(u8, name, "parseInt") and !std.mem.eql(u8, name, "parseFloat")) continue;
        if (owners[index]) |owner| reads[owner] = true;
    }
    var result: std.ArrayList(Found) = .empty;
    for (0..tree.tokens.len) |at| {
        const index: Ast.TokenIndex = @intCast(at);
        if (tested[index]) continue;
        const what: ?[]const u8 = switch (tree.tokenTag(index)) {
            .angle_bracket_left, .angle_bracket_left_equal, .angle_bracket_right, .angle_bracket_right_equal => if (owners[index]) |owner|
                if (reads[owner] and (bound(tree, index - 1) or bound(tree, index + 1))) "the screen sets a bound of a typed number: use a `Limit`" else null
            else
                null,
            .identifier => if (money(tree, index)) "the screen sums money: the use case gives the total" else null,
            else => null,
        };
        if (what) |text| try result.append(arena, .{ .line = tree.tokenLocation(0, index).line + 1, .what = text });
    }
    return result.items;
}

fn bound(tree: *const Ast, token: Ast.TokenIndex) bool {
    if (tree.tokenTag(token) != .number_literal) return false;
    const text = tree.tokenSlice(token);
    return !std.mem.eql(u8, text, "0") and !std.mem.eql(u8, text, "1");
}

fn money(tree: *const Ast, token: Ast.TokenIndex) bool {
    if (token == 0 or token + 1 >= tree.tokens.len) return false;
    if (tree.tokenTag(token - 1) != .period or tree.tokenTag(token + 1) != .l_paren) return false;
    const name = tree.tokenSlice(token);
    if (!std.mem.eql(u8, name, "plus") and !std.mem.eql(u8, name, "minus")) return false;
    return oneArgument(tree, token + 1);
}

/// Whether the call opened at `open` has no comma of its own: `a.plus(b)`, not `date.plus(month, n)`.
fn oneArgument(tree: *const Ast, open: Ast.TokenIndex) bool {
    var depth: usize = 0;
    var at = open;
    while (at < tree.tokens.len) : (at += 1) {
        switch (tree.tokenTag(at)) {
            .l_paren, .l_brace, .l_bracket => depth += 1,
            .r_paren, .r_brace, .r_bracket => {
                depth -= 1;
                if (depth == 0) return true;
            },
            .comma => if (depth == 1) return false,
            else => {},
        }
    }
    return true;
}

test "finds the bound of a typed number and the sum of money, out of the tests" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const parsed = try @import("build/tools/source.zig").parse(a,
        \\fn typed(text: []const u8) bool {
        \\    const value = std.fmt.parseInt(u16, text, 10) catch return false;
        \\    return value >= 1 and value <= 360;
        \\}
        \\fn column(at: u8) bool {
        \\    return at >= 12;
        \\}
        \\fn total(a: Money, b: Money) Money {
        \\    _ = date.plus(month, 2);
        \\    return a.plus(b);
        \\}
        \\test {
        \\    _ = x.minus(y);
        \\}
    );
    const found = try find(a, &parsed.tree, parsed.functions.len, parsed.owners);
    try std.testing.expectEqual(2, found.len);
    try std.testing.expectEqual(3, found[0].line);
    try std.testing.expectEqual(10, found[1].line);
}
