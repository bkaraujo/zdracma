//! Build module: organizes the `@import`s of the sources before the checks and the compilation, as
//! `organize_imports [--check] <build.conf> <directory>...`. In each `.zig` file it does two things:
//! - Order: the imports that open the file are written as two groups, separated by a blank line. First `std`,
//!   `builtin` and the aliases taken from them (`const Allocator = std.mem.Allocator;`), by name; then the imports
//!   of the project, by path, each followed by its own aliases (`const Book = books.Book;`), by name. A blank line
//!   follows the groups. The comments above an import go with it.
//! - Scope: an import of the project used only inside one function (or `test`) goes into it, with its aliases, on the
//!   line before the statement that uses it first, separated from the statement before by a blank line.
//!   It stays at the top when it is `pub` or has a `pub` alias, when a use is outside a function body (a type, a
//!   field, the signature, another declaration) or in more than one function, when the function would pass its
//!   `function_length`, a line would pass `line_length` or the file its `file_length`, or when it has `///`
//!   comments. When in doubt it stays: a name repeated anywhere else counts as a use.
//! Only the imports that open the file are touched; a file whose opening imports share a line with other code is left
//! as it is. The files that change are rewritten; with `--check` (the CI) they are only listed, and the exit fails.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Ast = std.zig.Ast;

const file_length = @import("build/rules/file_length.zig");
const function_length = @import("build/rules/function_length.zig");

/// The limits of `build.conf` that a move must keep.
pub const Limits = struct { function_length: u32, line_length: u32, file_length: u32 };

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    const check = args.len > 1 and std.mem.eql(u8, args[1], "--check");
    const first: usize = if (check) 2 else 1;
    if (args.len < first + 2) std.process.fatal("usage: {s} [--check] <build.conf> <directory>...", .{args[0]});

    var unorganized: usize = 0;
    for (args[first + 1 ..]) |root| unorganized += try organizeRoot(init, args[first], root, check);
    if (unorganized != 0) std.process.exit(1);
}

/// Organizes the `.zig` files under `root`; returns how many were not organized when only checking.
fn organizeRoot(init: std.process.Init, general: []const u8, root: []const u8, check: bool) !usize {
    const arena = init.arena.allocator();
    const io = init.io;

    const conf = @import("build/tools/conf.zig");
    const settings = try conf.load(io, arena, general, root);
    const limits: Limits = .{
        .function_length = settings.number("function_length"),
        .line_length = settings.number("line_length"),
        .file_length = settings.number("file_length"),
    };
    const dir = try std.Io.Dir.cwd().openDir(io, root, .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(arena);
    defer walker.deinit();

    var unorganized: usize = 0;
    while (try walker.next(io)) |item| {
        if (item.kind != .file or !std.mem.endsWith(u8, item.path, ".zig")) continue;
        const text = try dir.readFileAllocOptions(io, item.path, arena, .unlimited, .of(u8), 0);
        const organized = try organize(arena, text, limits);
        if (std.mem.eql(u8, organized, text)) continue;
        if (check) {
            std.debug.print("{s}/{s}:1: error: imports not organized: `zig build` organizes them\n", .{ root, item.path });
            unorganized += 1;
        } else {
            try dir.writeFile(io, .{ .sub_path = item.path, .data = organized });
        }
    }
    return unorganized;
}

/// `text` with its imports organized; the same text when there is nothing to do or the file is not understood.
pub fn organize(arena: Allocator, text: [:0]const u8, limits: Limits) ![]const u8 {
    const tree = try Ast.parse(arena, text, .{});
    if (tree.errors.len != 0) return text;
    const file = try File.read(arena, &tree, text) orelse return text;
    const moves = try file.findMoves(limits);
    const moved = try file.render(moves);
    if (fits(moved, limits)) return moved;
    // The blank lines of the moves would pass `file_length`: only the order.
    const ordered = try file.render(&.{});
    return if (fits(ordered, limits)) ordered else text;
}

fn fits(text: []const u8, limits: Limits) bool {
    const measured = file_length.measure(text);
    return measured.length <= measured.allowed orelse limits.file_length;
}

/// A declaration among the imports that open a file: `const <name> = @import("<path>")[.<field>...];` or an alias
/// `const <name> = <other>.<field>[.<field>...];`.
const Decl = struct {
    name: []const u8,
    /// The module of an import; empty in an alias.
    path: []const u8,
    /// An import with fields after it (`@import("x.zig").X`).
    chained: bool,
    public: bool,
    name_token: Ast.TokenIndex,
    /// The first name of an alias's value; 0 in an import.
    root_token: Ast.TokenIndex,
    /// Lines, from 0, of the declaration and of the comments above it (`comments` up to `first`).
    comments: usize,
    first: usize,
    last: usize,
    /// The index of the import this one belongs to: itself for an import.
    owner: usize = 0,
    /// The `;` that ends it.
    end: Ast.TokenIndex = 0,

    fn isImport(self: Decl) bool {
        return self.path.len != 0;
    }

    fn isStandard(self: Decl) bool {
        return std.mem.eql(u8, self.path, "std") or std.mem.eql(u8, self.path, "builtin");
    }
};

/// A function or `test` body: where a local import can go.
const Body = struct { first: Ast.TokenIndex, last: Ast.TokenIndex, block: Ast.Node.Index, function: ?Ast.Node.Index };

/// An import (with its aliases) to put into a body, before the statement on line `line`.
const Move = struct { owner: usize, line: usize, indent: []const u8, blank: bool };

/// A source split into lines, with the imports and aliases that open it (`decls`). All of it lives in `arena`.
const File = struct {
    arena: Allocator,
    tree: *const Ast,
    text: [:0]const u8,
    lines: []const []const u8,
    /// The offset where each line starts.
    starts: []const usize,
    decls: []Decl,

    fn read(arena: Allocator, tree: *const Ast, text: [:0]const u8) !?File {
        var lines: std.ArrayList([]const u8) = .empty;
        var starts: std.ArrayList(usize) = .empty;
        var offset: usize = 0;
        var split = std.mem.splitScalar(u8, text, '\n');
        while (split.next()) |line| {
            try lines.append(arena, line);
            try starts.append(arena, offset);
            offset += line.len + 1;
        }
        var file: File = .{ .arena = arena, .tree = tree, .text = text, .lines = lines.items, .starts = starts.items, .decls = &.{} };
        var decls: std.ArrayList(Decl) = .empty;
        for (tree.rootDecls()) |node| {
            const decl = file.match(node) orelse break;
            try decls.append(arena, decl);
        }
        file.decls = try file.rooted(decls.items);
        if (file.decls.len == 0) return null;
        if (!file.alone()) return null;
        file.attach();
        return file;
    }

    /// The declaration `node`, if it is an import or an alias.
    fn match(self: *const File, node: Ast.Node.Index) ?Decl {
        const tree = self.tree;
        const var_decl = tree.fullVarDecl(node) orelse return null;
        if (var_decl.extern_export_token != null or var_decl.threadlocal_token != null or var_decl.comptime_token != null) return null;
        if (var_decl.ast.type_node != .none or var_decl.ast.align_node != .none) return null;
        if (var_decl.ast.addrspace_node != .none or var_decl.ast.section_node != .none) return null;
        var token = var_decl.ast.mut_token;
        if (tree.tokenTag(token) != .keyword_const) return null;
        const name_token = token + 1;
        if (tree.tokenTag(name_token) != .identifier or tree.tokenTag(name_token + 1) != .equal) return null;
        token = name_token + 2;
        var decl: Decl = .{
            .name = tree.tokenSlice(name_token),
            .path = "",
            .chained = false,
            .public = var_decl.visib_token != null,
            .name_token = name_token,
            .root_token = 0,
            .comments = 0,
            .first = 0,
            .last = 0,
        };
        if (tree.tokenTag(token) == .builtin and std.mem.eql(u8, tree.tokenSlice(token), "@import")) {
            if (tree.tokenTag(token + 1) != .l_paren or tree.tokenTag(token + 2) != .string_literal) return null;
            if (tree.tokenTag(token + 3) != .r_paren) return null;
            decl.path = std.mem.trim(u8, tree.tokenSlice(token + 2), "\"");
            if (decl.path.len == 0) return null;
            token += 4;
        } else if (tree.tokenTag(token) == .identifier) {
            decl.root_token = token;
            token += 1;
            if (tree.tokenTag(token) != .period) return null;
        } else return null;
        while (tree.tokenTag(token) == .period) : (token += 2) {
            if (tree.tokenTag(token + 1) != .identifier) return null;
            decl.chained = true;
        }
        if (tree.tokenTag(token) != .semicolon) return null;
        decl.first = self.lineOf(var_decl.firstToken());
        decl.last = self.lineOf(token);
        decl.end = token;
        return decl;
    }

    /// The leading `decls` up to the first alias of a name that is not among them, each with its owner.
    fn rooted(self: *const File, found: []Decl) ![]Decl {
        var decls = found;
        while (true) {
            const cut = for (decls, 0..) |decl, index| {
                if (!decl.isImport() and indexOf(decls, self.tree.tokenSlice(decl.root_token)) == null) break index;
            } else decls.len;
            if (cut == decls.len) break;
            decls = decls[0..cut];
        }
        for (decls, 0..) |*decl, index| {
            var owner = index;
            var steps: usize = 0;
            while (!decls[owner].isImport()) : (steps += 1) {
                // Aliases of each other, never of an import: none of them is touched.
                if (steps > decls.len) return &.{};
                owner = indexOf(decls, self.tree.tokenSlice(decls[owner].root_token)).?;
            }
            decl.owner = owner;
        }
        return decls;
    }

    /// Whether every declaration starts a line and ends it, apart from a comment.
    fn alone(self: *const File) bool {
        var previous: ?usize = null;
        for (self.decls) |decl| {
            if (previous) |last| if (decl.first <= last) return false;
            if (self.lines[decl.first].len == 0 or self.lines[decl.first][0] == ' ') return false;
            const end = self.tree.tokenStart(decl.end) + 1 - self.starts[decl.last];
            const after = std.mem.trim(u8, self.lines[decl.last][end..], " \t\r");
            if (after.len != 0 and !std.mem.startsWith(u8, after, "//")) return false;
            previous = decl.last;
        }
        return true;
    }

    /// The comment lines between two declarations go with the one below; blank lines are dropped.
    fn attach(self: *File) void {
        for (self.decls, 0..) |*decl, index| {
            decl.comments = decl.first;
            if (index == 0) continue;
            var line = decl.first;
            while (line > self.decls[index - 1].last + 1) {
                line -= 1;
                if (!isBlank(self.lines[line])) decl.comments = line;
            }
        }
    }

    fn lineOf(self: *const File, token: Ast.TokenIndex) usize {
        const offset = self.tree.tokenStart(token);
        var low: usize = 0;
        var high: usize = self.starts.len;
        while (high - low > 1) {
            const middle = (low + high) / 2;
            if (self.starts[middle] <= offset) low = middle else high = middle;
        }
        return low;
    }

    /// The imports to move into a body.
    fn findMoves(self: *const File, limits: Limits) ![]const Move {
        const bodies = try self.findBodies();
        const lengths = try self.functionLengths(limits);
        const added = try self.arena.alloc(u32, lengths.len);
        @memset(added, 0);
        var moves: std.ArrayList(Move) = .empty;
        for (self.decls, 0..) |decl, index| {
            if (!decl.isImport() or decl.isStandard()) continue;
            const body = try self.onlyBody(index, bodies) orelse continue;
            const move = self.place(index, body) orelse continue;
            if (!self.shortEnough(index, move.indent, limits.line_length)) continue;
            const code = self.codeLines(index);
            if (body.function) |function| {
                const slot = for (lengths, 0..) |length, slot| {
                    if (length.node == function) break slot;
                } else continue;
                if (lengths[slot].length + added[slot] + code > lengths[slot].allowed) continue;
                added[slot] += code;
            }
            try moves.append(self.arena, move);
        }
        return moves.items;
    }

    fn findBodies(self: *const File) ![]const Body {
        const tree = self.tree;
        var bodies: std.ArrayList(Body) = .empty;
        for (0..tree.nodes.len) |index| {
            const node: Ast.Node.Index = @fromBackingInt(@intCast(index));
            const found: Body = switch (tree.nodeTag(node)) {
                .fn_decl => .{ .first = 0, .last = 0, .block = tree.nodeData(node).node_and_node[1], .function = node },
                .test_decl => .{ .first = 0, .last = 0, .block = tree.nodeData(node).opt_token_and_node[1], .function = null },
                else => continue,
            };
            try bodies.append(self.arena, .{
                .first = tree.firstToken(found.block),
                .last = tree.lastToken(found.block),
                .block = found.block,
                .function = found.function,
            });
        }
        return bodies.items;
    }

    /// A function's lines of code and the most it may have: its own allowance, or else the limit.
    const Length = struct { node: Ast.Node.Index, length: u32, allowed: u32 };

    fn functionLengths(self: *const File, limits: Limits) ![]const Length {
        const source = @import("build/tools/source.zig");
        const parsed = try source.parse(self.arena, self.text);
        const measured = try function_length.measure(self.arena, self.text);
        const result = try self.arena.alloc(Length, measured.len);
        for (parsed.functions, measured, result) |function, length, *slot| {
            slot.* = .{ .node = function.node, .length = length.length, .allowed = length.allowed orelse limits.function_length };
        }
        return result;
    }

    /// The body where every use of the import `owner` and of its aliases is, when there is only one.
    fn onlyBody(self: *const File, owner: usize, bodies: []const Body) !?Body {
        const tree = self.tree;
        const uses = try self.arena.alloc(usize, self.decls.len);
        @memset(uses, 0);
        var found: ?Body = null;
        for (self.decls) |decl| {
            if (decl.owner != owner) continue;
            if (decl.public) return null;
            if (decl.comments < decl.first and self.hasDocComment(decl)) return null;
        }
        for (0..tree.tokens.len) |index| {
            const token: Ast.TokenIndex = @intCast(index);
            if (tree.tokenTag(token) != .identifier) continue;
            if (token > 0 and tree.tokenTag(token - 1) == .period) continue;
            const named = self.ownedNamed(owner, tree.tokenSlice(token)) orelse continue;
            if (self.isDeclToken(owner, token)) continue;
            const body = innermost(bodies, token) orelse return null;
            if (found) |previous| if (previous.block != body.block) return null;
            found = body;
            uses[named] += 1;
        }
        for (self.decls, 0..) |decl, index| {
            if (decl.owner != owner) continue;
            // An alias nobody uses would be an unused local; an import used only by its aliases is fine.
            if (uses[index] == 0 and (!decl.isImport() or !self.hasAliases(owner))) return null;
        }
        return found;
    }

    fn hasDocComment(self: *const File, decl: Decl) bool {
        for (self.lines[decl.comments..decl.first]) |line| {
            if (std.mem.startsWith(u8, std.mem.trimStart(u8, line, " \t"), "///")) return true;
        }
        return false;
    }

    fn hasAliases(self: *const File, owner: usize) bool {
        for (self.decls, 0..) |decl, index| {
            if (index != owner and decl.owner == owner) return true;
        }
        return false;
    }

    /// The declaration of the group of `owner` named `name`.
    fn ownedNamed(self: *const File, owner: usize, name: []const u8) ?usize {
        for (self.decls, 0..) |decl, index| {
            if (decl.owner == owner and std.mem.eql(u8, decl.name, name)) return index;
        }
        return null;
    }

    /// The names that declare the group and the first names of its aliases: not uses.
    fn isDeclToken(self: *const File, owner: usize, token: Ast.TokenIndex) bool {
        for (self.decls) |decl| {
            if (decl.owner != owner) continue;
            if (decl.name_token == token or (!decl.isImport() and decl.root_token == token)) return true;
        }
        return false;
    }

    /// The statement of `body` that holds the first use: the move goes on the line before it and its comments.
    fn place(self: *const File, owner: usize, body: Body) ?Move {
        const tree = self.tree;
        var first_use: ?Ast.TokenIndex = null;
        for (body.first..body.last + 1) |index| {
            const token: Ast.TokenIndex = @intCast(index);
            if (tree.tokenTag(token) != .identifier or tree.tokenTag(token - 1) == .period) continue;
            if (self.ownedNamed(owner, tree.tokenSlice(token)) == null) continue;
            first_use = token;
            break;
        }
        var buffer: [2]Ast.Node.Index = undefined;
        const statements = tree.blockStatements(&buffer, body.block) orelse return null;
        var position: ?usize = null;
        for (statements, 0..) |statement, index| {
            if (tree.firstToken(statement) <= first_use.?) position = index;
        }
        const index = position orelse return null;
        const start = tree.firstToken(statements[index]);
        var line = self.lineOf(start);
        const text = self.lines[line];
        const column = tree.tokenStart(start) - self.starts[line];
        if (!isBlank(text[0..column])) return null;
        const indent = text[0..column];
        while (line > 0 and isComment(self.lines[line - 1])) line -= 1;
        // A body opened on the statement's line (`{ return x; }`) has no line before it to take the import.
        if (line <= self.lineOf(body.first)) return null;
        return .{ .owner = owner, .line = line, .indent = indent, .blank = index != 0 and !isBlank(self.lines[line - 1]) };
    }

    fn shortEnough(self: *const File, owner: usize, indent: []const u8, limit: u32) bool {
        for (self.decls) |decl| {
            if (decl.owner != owner) continue;
            for (self.lines[decl.comments .. decl.last + 1]) |line| {
                const length = indent.len + (std.unicode.utf8CountCodepoints(line) catch line.len);
                if (length > limit) return false;
            }
        }
        return true;
    }

    /// The lines of code of the group of `owner`: comments don't count.
    fn codeLines(self: *const File, owner: usize) u32 {
        var count: u32 = 0;
        for (self.decls) |decl| {
            if (decl.owner == owner) count += @intCast(decl.last - decl.first + 1);
        }
        return count;
    }

    /// The text with the opening imports in order, without the ones of `moves`, which go into their bodies.
    fn render(self: *const File, moves: []const Move) ![]const u8 {
        var out: std.ArrayList(u8) = .empty;
        const region_first = self.decls[0].first;
        const region_last = self.decls[self.decls.len - 1].last;
        for (self.lines[0..region_first]) |line| try appendLine(self.arena, &out, line);
        const opening = try self.header(moves);
        for (opening) |line| try appendLine(self.arena, &out, line);
        var next = region_last + 1;
        if (opening.len == 0) {
            // Nothing left at the top: the blank line that followed goes too.
            const blank_before = region_first == 0 or isBlank(self.lines[region_first - 1]);
            if (blank_before and next < self.lines.len - 1 and isBlank(self.lines[next])) next += 1;
        } else if (next < self.lines.len - 1 and !isBlank(self.lines[next])) {
            try appendLine(self.arena, &out, "");
        }
        for (self.lines[next..], next..) |line, number| {
            try self.insertMoves(&out, moves, number);
            if (number == self.lines.len - 1) {
                try out.appendSlice(self.arena, line);
            } else {
                try appendLine(self.arena, &out, line);
            }
        }
        return out.items;
    }

    fn insertMoves(self: *const File, out: *std.ArrayList(u8), moves: []const Move, number: usize) !void {
        var here: std.ArrayList(usize) = .empty;
        var blank = false;
        for (moves) |move| {
            if (move.line != number) continue;
            try here.append(self.arena, move.owner);
            blank = blank or move.blank;
        }
        if (here.items.len == 0) return;
        std.mem.sort(usize, here.items, self, importBefore);
        if (blank) try appendLine(self.arena, out, "");
        const indent = for (moves) |move| {
            if (move.line == number) break move.indent;
        } else unreachable;
        for (here.items) |owner| {
            for (try self.groupOf(owner)) |index| {
                const decl = self.decls[index];
                for (self.lines[decl.comments .. decl.last + 1]) |line| {
                    try out.appendSlice(self.arena, indent);
                    try appendLine(self.arena, out, line);
                }
            }
        }
    }

    /// The opening lines: `std`, `builtin` and their aliases, a blank line, the imports of the project.
    fn header(self: *const File, moves: []const Move) ![]const []const u8 {
        var standard: std.ArrayList(usize) = .empty;
        var project: std.ArrayList(usize) = .empty;
        for (self.decls, 0..) |decl, index| {
            if (!decl.isImport() or isMoved(moves, index)) continue;
            if (decl.isStandard()) try standard.append(self.arena, index) else try project.append(self.arena, index);
        }
        std.mem.sort(usize, standard.items, self, importBefore);
        std.mem.sort(usize, project.items, self, importBefore);

        var lines: std.ArrayList([]const u8) = .empty;
        // The imports of `std` and `builtin` first, then all their aliases by name.
        for (standard.items) |index| try self.appendDecl(&lines, index);
        var aliases: std.ArrayList(usize) = .empty;
        for (standard.items) |owner| try self.appendAliases(&aliases, owner);
        std.mem.sort(usize, aliases.items, self, nameBefore);
        for (aliases.items) |index| try self.appendDecl(&lines, index);
        if (lines.items.len != 0 and project.items.len != 0) try lines.append(self.arena, "");
        for (project.items) |owner| {
            for (try self.groupOf(owner)) |index| try self.appendDecl(&lines, index);
        }
        return lines.items;
    }

    /// The import `owner` and then its aliases, by name.
    fn groupOf(self: *const File, owner: usize) ![]const usize {
        var aliases: std.ArrayList(usize) = .empty;
        try self.appendAliases(&aliases, owner);
        std.mem.sort(usize, aliases.items, self, nameBefore);
        try aliases.insert(self.arena, 0, owner);
        return aliases.items;
    }

    fn appendAliases(self: *const File, into: *std.ArrayList(usize), owner: usize) !void {
        for (self.decls, 0..) |decl, index| {
            if (index != owner and decl.owner == owner) try into.append(self.arena, index);
        }
    }

    fn appendDecl(self: *const File, into: *std.ArrayList([]const u8), index: usize) !void {
        const decl = self.decls[index];
        try into.appendSlice(self.arena, self.lines[decl.comments .. decl.last + 1]);
    }

    /// By path; the plain import before the one with fields; then by name.
    fn importBefore(self: *const File, left: usize, right: usize) bool {
        const a = self.decls[left];
        const b = self.decls[right];
        if (std.mem.eql(u8, a.path, b.path)) {
            if (a.chained != b.chained) return !a.chained;
            return std.mem.order(u8, a.name, b.name) == .lt;
        }
        // `std` before `builtin`; the others by path.
        if (a.isStandard() and b.isStandard()) return std.mem.eql(u8, a.path, "std");
        return std.mem.order(u8, a.path, b.path) == .lt;
    }

    fn nameBefore(self: *const File, left: usize, right: usize) bool {
        return std.mem.order(u8, self.decls[left].name, self.decls[right].name) == .lt;
    }
};

fn isMoved(moves: []const Move, owner_or_alias: usize) bool {
    for (moves) |move| if (move.owner == owner_or_alias) return true;
    return false;
}

fn innermost(bodies: []const Body, token: Ast.TokenIndex) ?Body {
    var found: ?Body = null;
    for (bodies) |body| {
        if (token < body.first or token > body.last) continue;
        if (found) |previous| if (previous.first > body.first) continue;
        found = body;
    }
    return found;
}

fn indexOf(decls: []const Decl, name: []const u8) ?usize {
    for (decls, 0..) |decl, index| if (std.mem.eql(u8, decl.name, name)) return index;
    return null;
}

fn isBlank(line: []const u8) bool {
    return std.mem.trim(u8, line, " \t\r").len == 0;
}

fn isComment(line: []const u8) bool {
    return std.mem.startsWith(u8, std.mem.trimStart(u8, line, " \t"), "//");
}

fn appendLine(arena: Allocator, out: *std.ArrayList(u8), line: []const u8) !void {
    try out.appendSlice(arena, line);
    try out.append(arena, '\n');
}

/// The limits of `expectOrganized`, wide enough not to keep any import of its tests where it is.
const test_limits: Limits = .{ .function_length = 100, .line_length = 150, .file_length = 2000 };

fn expectOrganized(expected: []const u8, text: [:0]const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const organized = try organize(arena.allocator(), text, test_limits);
    try std.testing.expectEqualStrings(expected, organized);
    // Organizing again changes nothing.
    const again = try organize(arena.allocator(), try arena.allocator().dupeSentinel(u8, organized, 0), test_limits);
    try std.testing.expectEqualStrings(organized, again);
}

test "orders std, builtin and their aliases, then the project by path with each import's aliases" {
    try expectOrganized(
        \\//! Doc.
        \\const std = @import("std");
        \\const builtin = @import("builtin");
        \\const Allocator = std.mem.Allocator;
        \\const Io = std.Io;
        \\
        \\const books = @import("app/book.zig");
        \\const Book = books.Book;
        \\// The ledger.
        \\const ledger = @import("domain/ledger.zig");
        \\const Entry = ledger.Entry;
        \\const Ledger = ledger.Ledger;
        \\const Theme = @import("ui/theme.zig").Theme;
        \\
        \\const module_name: []const u8 = "x";
        \\pub fn f(a: Allocator, b: *Book, l: Ledger, e: Entry, t: Theme, i: Io) void {
        \\    _ = .{ a, b, l, e, t, i, builtin };
        \\}
        \\
    ,
        \\//! Doc.
        \\const std = @import("std");
        \\const Theme = @import("ui/theme.zig").Theme;
        \\const Io = std.Io;
        \\const Book = books.Book;
        \\// The ledger.
        \\const ledger = @import("domain/ledger.zig");
        \\const Ledger = ledger.Ledger;
        \\const Allocator = std.mem.Allocator;
        \\const books = @import("app/book.zig");
        \\const builtin = @import("builtin");
        \\const Entry = ledger.Entry;
        \\const module_name: []const u8 = "x";
        \\pub fn f(a: Allocator, b: *Book, l: Ledger, e: Entry, t: Theme, i: Io) void {
        \\    _ = .{ a, b, l, e, t, i, builtin };
        \\}
        \\
    );
}

test "moves an import used in one function to the statement that uses it first" {
    try expectOrganized(
        \\const std = @import("std");
        \\
        \\const kept = @import("kept.zig");
        \\
        \\pub fn f() void {
        \\    kept.a();
        \\
        \\    const once = @import("once.zig");
        \\    const Once = once.Once;
        \\    // Comment of the statement.
        \\    if (true) Once.go(once.x);
        \\}
        \\
        \\test "g" {
        \\    const only_test = @import("only_test.zig");
        \\    only_test.run();
        \\    kept.b();
        \\}
        \\
    ,
        \\const std = @import("std");
        \\const once = @import("once.zig");
        \\const kept = @import("kept.zig");
        \\const Once = once.Once;
        \\const only_test = @import("only_test.zig");
        \\
        \\pub fn f() void {
        \\    kept.a();
        \\    // Comment of the statement.
        \\    if (true) Once.go(once.x);
        \\}
        \\
        \\test "g" {
        \\    only_test.run();
        \\    kept.b();
        \\}
        \\
    );
}

test "keeps at the top what is pub, in a signature, a type, two functions or documented" {
    const text =
        \\const std = @import("std");
        \\
        \\const a = @import("a.zig");
        \\pub const b = @import("b.zig");
        \\const c = @import("c.zig");
        \\const d = @import("d.zig");
        \\/// Doc.
        \\const e = @import("e.zig");
        \\const f = @import("f.zig");
        \\pub const F = f.F;
        \\const g = @import("g.zig");
        \\
        \\const S = struct { field: c.C };
        \\
        \\fn one(x: a.A) void {
        \\    d.x(x);
        \\    b.y();
        \\    e.z();
        \\    _ = F;
        \\    g.w();
        \\}
        \\
        \\fn two() void {
        \\    d.x(.{});
        \\    var g = 0;
        \\}
        \\
    ;
    try expectOrganized(text, text);
}

test "keeps an import whose move would pass the function length or the line length" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text =
        \\const a = @import("a.zig");
        \\
        \\fn f() void {
        \\    a.x();
        \\}
        \\
    ;
    try std.testing.expectEqualStrings(text, try organize(arena.allocator(), text, .{
        .function_length = 3,
        .line_length = 150,
        .file_length = 2000,
    }));
    try std.testing.expectEqualStrings(text, try organize(arena.allocator(), text, .{
        .function_length = 100,
        .line_length = 30,
        .file_length = 2000,
    }));
}

test "leaves a file whose opening imports share a line with other code, or that does not parse" {
    const shared = "const a = @import(\"a.zig\"); const b = 1;\nconst c = @import(\"c.zig\");\n";
    try expectOrganized(shared, shared);
    const broken = "const b = @import(\"b.zig\");\nconst a = @import(\"a.zig\");\nfn {\n";
    try expectOrganized(broken, broken);
}

test "an import used only in a nested function goes into that one; a body on one line keeps it out" {
    try expectOrganized(
        \\const one_line = @import("one_line.zig");
        \\
        \\fn outer() void {
        \\    const S = struct {
        \\        fn nested() void {
        \\            const inner = @import("inner.zig");
        \\            inner.x();
        \\        }
        \\    };
        \\    _ = S;
        \\}
        \\
        \\fn short() void { one_line.x(); }
        \\
    ,
        \\const one_line = @import("one_line.zig");
        \\const inner = @import("inner.zig");
        \\
        \\fn outer() void {
        \\    const S = struct {
        \\        fn nested() void {
        \\            inner.x();
        \\        }
        \\    };
        \\    _ = S;
        \\}
        \\
        \\fn short() void { one_line.x(); }
        \\
    );
}
