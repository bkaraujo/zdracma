//! Build rule: fails when a `var` is never mutated, and so must be `const`.
//! Run by `build.of_mutability.zig`; it has no limit nor comment that allows an exception.
//! The compiler already refuses a local `var` that is only read. This rule is about what it lets through, because it
//! takes any address and any method call as a mutation, and doesn't look at the containers:
//! - `&x` or `x[a..b]` given to a `*const T` or `[]const T`;
//! - a method that takes `self: T` or `self: *const T`;
//! - a slice or a pointer never reassigned: what changes is what it points to;
//! - `_ = &x`;
//! - a `var` of a container, or of the file.
//! What `types.zig` can't follow counts as a mutation, so what it reports is right, but it may miss some. The `pub` ones
//! of a container are left out (another file may change them), as are `extern` and `export`.
const std = @import("std");
const Ast = std.zig.Ast;
const Token = Ast.TokenIndex;

const conf = @import("build/tools/conf.zig");
const group = @import("build/tools/group.zig");
const sources = @import("build/tools/source_index.zig");
const typing = @import("build/tools/types.zig");
const Type = typing.Type;

/// The rule reads the same for every directory. The allocator is kept for the index of the files.
pub const Context = *State;

/// `index` is null until the first file, whose unit has the `Io` and the directory of `std` it needs.
pub const State = struct { arena: std.mem.Allocator, index: ?sources.Index = null };

pub fn read(arena: std.mem.Allocator, _: conf.Conf) !Context {
    const state = try arena.create(State);
    state.* = .{ .arena = arena };
    return state;
}

pub fn check(unit: *group.Unit, state: Context) !usize {
    if (state.index == null) {
        state.index = .{ .arena = state.arena, .io = unit.io, .std_dir = unit.std_dir };
    }
    const index = &state.index.?;
    const path = try std.fs.path.resolve(unit.arena, &.{ unit.root, unit.path });
    const file = (index.files.get(path) orelse null) orelse try index.add(path, unit.text);
    const found = try find(index, file);
    for (found) |variable| {
        std.debug.print("{s}/{s}:{d}: error: '{s}' is never mutated: use const\n", .{ unit.root, unit.path, variable.line, variable.name });
    }
    return found.len;
}

/// A variable that must be `const`; `line` counts from 1.
pub const Found = struct { name: []const u8, line: usize };

/// The variables of `file` never mutated, in order.
pub fn find(index: *sources.Index, file: *const sources.File) ![]const Found {
    const tree = &file.tree;
    var result: std.ArrayList(Found) = .empty;
    if (tree.errors.len != 0) return result.items;
    const places = try writtenPlaces(index.arena, file);
    var search: Search = .{ .types = .{ .index = index }, .file = file, .written = places };
    for (0..tree.tokens.len) |position| {
        const token: Token = @intCast(position);
        if (tree.tokenTag(token) != .keyword_var or tree.tokenTag(token + 1) != .identifier) continue;
        const node = file.at(token) orelse continue;
        const declared = tree.fullVarDecl(node) orelse continue;
        const local = file.isLocal(token);
        if (declared.extern_export_token != null or (!local and declared.visib_token != null)) continue;
        if (try search.isMutated(token + 1, node, local)) continue;
        try result.append(index.arena, .{ .name = tree.tokenSlice(token + 1), .line = tree.tokenLocation(0, token).line + 1 });
    }
    return result.items;
}

/// The tokens of the places written in another way than by an assignment: what a `|*item|` captures, the left side of
/// a destructuring and the operands of an `asm`.
fn writtenPlaces(arena: std.mem.Allocator, file: *const sources.File) ![]const bool {
    const tree = &file.tree;
    const result = try arena.alloc(bool, tree.tokens.len);
    @memset(result, false);
    for (0..tree.nodes.len) |position| {
        const node: Ast.Node.Index = @fromBackingInt(@intCast(position));
        if (tree.nodeTag(node) == .assign_destructure) {
            const full = tree.assignDestructure(node);
            @memset(result[tree.firstToken(node)..full.ast.equal_token], true);
        } else if (tree.fullAsm(node) != null) {
            @memset(result[tree.firstToken(node) .. tree.lastToken(node) + 1], true);
        } else if (tree.fullSwitch(node)) |full| {
            for (full.ast.cases) |case| {
                const prong = tree.fullSwitchCase(case) orelse continue;
                if (hasPointer(tree, prong.payload_token)) markOperand(tree, result, full.ast.condition);
            }
        } else if (tree.fullIf(node)) |full| {
            if (hasPointer(tree, full.payload_token)) markOperand(tree, result, full.ast.cond_expr);
        } else if (tree.fullWhile(node)) |full| {
            if (hasPointer(tree, full.payload_token)) markOperand(tree, result, full.ast.cond_expr);
        } else if (tree.fullFor(node)) |full| {
            if (hasPointer(tree, full.payload_token)) for (full.ast.inputs) |input| markOperand(tree, result, input);
        }
    }
    return result;
}

fn markOperand(tree: *const Ast, places: []bool, node: Ast.Node.Index) void {
    @memset(places[tree.firstToken(node) .. tree.lastToken(node) + 1], true);
}

/// Whether one of the names captured from `first` on, up to the closing `|`, has a `*`.
fn hasPointer(tree: *const Ast, first: ?Token) bool {
    var token = first orelse return false;
    while (true) : (token += 1) switch (tree.tokenTag(token)) {
        .asterisk => return true,
        .identifier, .comma => {},
        else => return false,
    };
}

/// Looks through the uses of a variable of `file` for one that may change it. `written` has, by token, the result of
/// `writtenPlaces`.
const Search = struct {
    types: typing.Types,
    file: *const sources.File,
    written: []const bool,

    /// Whether a use of the variable declared at `name` may change it.
    fn isMutated(self: *Search, name: Token, node: Ast.Node.Index, local: bool) !bool {
        const tree = &self.file.tree;
        const text = tree.tokenSlice(name);
        const open = self.file.enclosing[name];
        const first = open orelse 0;
        const last = if (open) |token| self.file.closing[token] else tree.tokens.len - 1;
        const declared = try self.types.ofDeclaration(.{ .file = self.file, .node = node });
        for (if (local) first else 0..if (local) last else tree.tokens.len) |position| {
            const token: Token = @intCast(position);
            if (token == name or tree.tokenTag(token) != .identifier or !std.mem.eql(u8, tree.tokenSlice(token), text)) continue;
            if (token > 0 and tree.tokenTag(token - 1) == .period) {
                // `Container.name`, or the field of something else: which one it is doesn't matter here.
                if (!local) return true;
                continue;
            }
            if (self.file.at(token) == null) continue;
            if (try self.isWritten(token, declared)) return true;
        }
        return false;
    }

    /// Whether the use at `first` may change the variable: it follows `x.a[i].b` while still inside what `x` stores.
    fn isWritten(self: *Search, first: Token, declared: Type) !bool {
        const tree = &self.file.tree;
        var held = declared;
        var token = first + 1;
        // `@field(x, name)` may be what is assigned.
        if (tree.tokenTag(first - 1) == .l_paren and std.mem.eql(u8, tree.tokenSlice(first - 2), "@field")) return true;
        while (true) switch (tree.tokenTag(token)) {
            .period_asterisk => return false,
            .period => {
                if (held == .pointer) return false;
                if (tree.tokenTag(token + 1) == .question_mark) {
                    held = held.payload();
                    token += 2;
                    continue;
                }
                const name = tree.tokenSlice(token + 1);
                if (tree.tokenTag(token + 2) == .l_paren) return self.changesReceiver(held, name);
                held = try self.types.field(held, name);
                token += 2;
            },
            .l_bracket => {
                if (held == .pointer) return false;
                const node = self.file.at(token) orelse return true;
                const close = self.file.closing[token];
                if (tree.fullSlice(node) != null) return self.slicedIsWritten(first, close + 1);
                held = self.types.element(held);
                token = close + 1;
            },
            else => break,
        };
        if (tree.tokenTag(first - 1) == .ampersand and self.isAddress(first - 1)) return !try self.expectsConst(first - 1);
        if (isAssignment(tree.tokenTag(token))) return true;
        // `for (slice) |*item|` changes the items, not the slice; `if (pointer) |*item|` changes the pointer.
        return self.written[first] and !(held == .pointer and self.isLoopInput(first));
    }

    fn slicedIsWritten(self: *Search, first: Token, after: Token) !bool {
        const tree = &self.file.tree;
        return switch (tree.tokenTag(after)) {
            .period => !std.mem.eql(u8, tree.tokenSlice(after + 1), "len"),
            .l_bracket, .period_asterisk => true,
            else => !try self.expectsConst(first),
        };
    }

    /// Whether calling the method `name` of a value of type `held` may change it.
    fn changesReceiver(self: *Search, held: Type, name: []const u8) !bool {
        if (held != .container) return true;
        const called = try self.types.functionIn(held, name) orelse
            // A field that is a pointer to a function is only read.
            return held.container.file.field(held.container.node, name) == null;
        return switch (try self.types.parameter(called.function, 0)) {
            .pointer => |pointer| !pointer.is_const,
            .unknown => true,
            else => false,
        };
    }

    fn isAddress(self: *Search, token: Token) bool {
        const node = self.file.at(token) orelse return false;
        return self.file.tree.nodeTag(node) == .address_of;
    }

    /// Whether the pointer that starts at `first` goes to where only a pointer to `const` is asked for.
    fn expectsConst(self: *Search, first: Token) !bool {
        const tree = &self.file.tree;
        const before = tree.tokenTag(first - 1);
        if (before == .equal and std.mem.eql(u8, tree.tokenSlice(first - 2), "_")) return true;
        if (self.isLoopInput(first)) return !self.written[first];
        const expected = (try self.types.expected(self.file, first)).payload();
        return expected == .pointer and expected.pointer.is_const;
    }

    /// Whether what starts at `first` is a whole input of a `for`.
    fn isLoopInput(self: *Search, first: Token) bool {
        const open = self.file.enclosing[first] orelse return false;
        if (open == 0 or self.file.tree.tokenTag(open - 1) != .keyword_for) return false;
        const before = self.file.tree.tokenTag(first - 1);
        return before == .l_paren or before == .comma;
    }
};

fn isAssignment(tag: std.zig.Token.Tag) bool {
    return tag == .equal or (std.mem.endsWith(u8, @tagName(tag), "_equal") and switch (tag) {
        .equal_equal, .bang_equal, .angle_bracket_left_equal, .angle_bracket_right_equal => false,
        else => true,
    });
}

fn expectFound(text: [:0]const u8, expected: []const []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var index: sources.Index = .{ .arena = arena.allocator(), .io = std.testing.io, .std_dir = "" };
    const found = try find(&index, try index.add("a.zig", text));
    for (0..@min(found.len, expected.len)) |at| try std.testing.expectEqualStrings(expected[at], found[at].name);
    try std.testing.expectEqual(expected.len, found.len);
}

test "an address counts only where a mutable pointer is asked for" {
    try expectFound(
        \\const Options = struct { bytes: []const u8, out: []u8 };
        \\fn look(bytes: []const u8) void {}
        \\fn fill(bytes: []u8) void {}
        \\fn any(bytes: anytype) void {}
        \\fn f() void {
        \\    var a = [_]u8{1};
        \\    look(&a);
        \\    var b = [_]u8{1};
        \\    fill(&b);
        \\    var c = [_]u8{1};
        \\    look(c[0..1]);
        \\    var d = [_]u8{1};
        \\    fill(d[0..1]);
        \\    var e = [_]u8{1};
        \\    any(&e);
        \\    var g = [_]u8{1};
        \\    var h = [_]u8{1};
        \\    const options: Options = .{ .bytes = &g, .out = &h };
        \\    var i: u8 = 1;
        \\    _ = &i;
        \\    var j: u8 = 1;
        \\    const p = &j;
        \\}
    , &.{ "a", "c", "g", "i" });
}

test "a method counts only when it takes a mutable receiver" {
    try expectFound(
        \\const Box = struct {
        \\    n: u8,
        \\    call: *const fn () void,
        \\    fn init() Box { return .{ .n = 1 }; }
        \\    fn close(self: Box) void {}
        \\    fn look(self: *const Box) void {}
        \\    fn add(self: *Box) void {}
        \\    fn any(self: anytype) void {}
        \\};
        \\const Pair = struct { box: Box, far: *Box };
        \\fn f(given: Pair) void {
        \\    var a = Box.init();
        \\    a.close();
        \\    a.look();
        \\    a.call();
        \\    var b: Box = .init();
        \\    b.look();
        \\    b.add();
        \\    var c = Box.init();
        \\    c.any();
        \\    var d = given;
        \\    d.far.add();
        \\    var e = given;
        \\    e.box.add();
        \\    var g = missing();
        \\    g.close();
        \\}
    , &.{ "a", "d" });
}

test "a slice or a pointer counts only when it is reassigned" {
    try expectFound(
        \\fn f(all: []u8, one: *u8, maybe: ?*u8) void {
        \\    var a = all;
        \\    a[0] = 1;
        \\    for (a) |*item| item.* = 2;
        \\    fill(a[1..]);
        \\    var b = all;
        \\    b = b[1..];
        \\    var c = one;
        \\    c.* += 1;
        \\    var d = maybe;
        \\    if (d) |*item| item.* = one;
        \\    var e: [2]u8 = .{ 1, 2 };
        \\    for (&e) |*item| item.* = 2;
        \\    var g: [2]u8 = .{ 1, 2 };
        \\    for (&g) |item| look(item);
        \\    var h: [2]u8 = .{ 1, 2 };
        \\    h[0] <<= 1;
        \\    var i: S = .{ .x = 1 };
        \\    @field(i, "x") = 2;
        \\}
    , &.{ "a", "c", "g" });
}

test "destructuring, switch captures and the variables of containers" {
    try expectFound(
        \\var read: u8 = 1;
        \\var changed: u8 = 1;
        \\pub var seen: u8 = 1;
        \\extern var outside: u8;
        \\var qualified: u8 = 1;
        \\const S = struct { var inner: u8 = 0; };
        \\fn f() void {
        \\    changed = read;
        \\    Self.qualified = S.inner;
        \\    var a: u8 = 1;
        \\    a, const b = pair();
        \\    var c: U = .{ .x = 1 };
        \\    switch (c) { .x => |*x| x.* = 2 }
        \\    var d: u8, const e = pair();
        \\    look(&d);
        \\}
        \\fn look(x: *const u8) void {}
    , &.{ "read", "d" });
}
