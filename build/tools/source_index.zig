//! The sources `types.zig` looks into, each read and parsed once: the ones of the project and the ones of Zig's `std`
//! they lead to. A `File` finds its declarations by name and its nodes by token, which the tree alone does not.
const std = @import("std");
const Ast = std.zig.Ast;
const Node = Ast.Node.Index;
const Token = Ast.TokenIndex;

/// What a name declares, seen between the tokens `start` and `end`. The `node` of a parameter is its type.
pub const Declaration = struct {
    kind: enum { variable, function, parameter },
    node: Node,
    start: Token,
    end: Token,
};

/// A container or a function and its first and last tokens, both inside.
const Span = struct { node: Node, start: Token, end: Token };

/// A source parsed, with the tables that answer by token or by name. It lives in the arena of its `Index`.
pub const File = struct {
    path: []const u8,
    tree: Ast,
    /// The node each token is the main one of.
    nodes: []const ?Node,
    /// The bracket each token is directly inside of, and the one that closes it.
    enclosing: []const ?Token,
    closing: []const Token,
    /// The `var` or `const` whose value comes after each `=`.
    initialized: std.AutoHashMapUnmanaged(Token, Node),
    declarations: std.StringHashMapUnmanaged(std.ArrayList(Declaration)),
    containers: []const Span,
    functions: []const Span,

    /// The node that has `token` as its main one.
    pub fn at(self: *const File, token: Token) ?Node {
        return self.nodes[token];
    }

    /// What `name` is at `token`. Zig has no shadowing, except by the containers one inside the other: the innermost.
    pub fn lookup(self: *const File, token: Token, name: []const u8) ?Declaration {
        const all = self.declarations.getPtr(name) orelse return null;
        var result: ?Declaration = null;
        for (all.items) |found| {
            if (token < found.start or token > found.end) continue;
            if (result == null or found.start >= result.?.start) result = found;
        }
        return result;
    }

    /// The declaration `name` of a container.
    pub fn member(self: *const File, container: Node, name: []const u8) ?Node {
        var pair: [2]Node = undefined;
        const full = self.tree.fullContainerDecl(&pair, container) orelse return null;
        for (full.ast.members) |node| {
            var single: [1]Node = undefined;
            const token = if (self.tree.fullVarDecl(node)) |declared|
                declared.ast.mut_token + 1
            else if (self.tree.fullFnProto(&single, node)) |proto|
                proto.name_token orelse continue
            else
                continue;
            if (std.mem.eql(u8, self.tree.tokenSlice(token), name)) return node;
        }
        return null;
    }

    /// The type of the field `name` of a container.
    pub fn field(self: *const File, container: Node, name: []const u8) ?Node {
        var pair: [2]Node = undefined;
        const full = self.tree.fullContainerDecl(&pair, container) orelse return null;
        for (full.ast.members) |node| {
            const found = self.tree.fullContainerField(node) orelse continue;
            if (std.mem.eql(u8, self.tree.tokenSlice(found.ast.main_token), name)) return found.ast.type_expr.unwrap();
        }
        return null;
    }

    /// Whether what is declared at `token` is inside a block, and not a member of a container.
    pub fn isLocal(self: *const File, token: Token) bool {
        const open = self.enclosing[token] orelse return false;
        // The brace of a block is the main token of its node; the one of a container is not.
        return self.at(open) != null;
    }

    /// The innermost container that has `token`: the file itself, if no other.
    pub fn containerAt(self: *const File, token: Token) Node {
        return innermost(self.containers, token) orelse .root;
    }

    /// The innermost function that has `token`.
    pub fn functionAt(self: *const File, token: Token) ?Node {
        return innermost(self.functions, token);
    }

    /// What the function returns, if it has a single `return` of its own.
    pub fn onlyReturn(self: *const File, function: Node) ?Node {
        var result: ?Node = null;
        for (self.tree.firstToken(function)..self.tree.lastToken(function) + 1) |index| {
            const token: Token = @intCast(index);
            if (self.tree.tokenTag(token) != .keyword_return or self.functionAt(token) != function) continue;
            if (result != null) return null;
            const node = self.at(token) orelse return null;
            result = self.tree.nodeData(node).opt_node.unwrap() orelse return null;
        }
        return result;
    }
};

fn innermost(spans: []const Span, token: Token) ?Node {
    var result: ?Span = null;
    for (spans) |span| {
        if (token < span.start or token > span.end) continue;
        if (result == null or span.start >= result.?.start) result = span;
    }
    return if (result) |span| span.node else null;
}

/// The files read so far, kept so that each is read and parsed once. Everything it makes stays in `arena`.
pub const Index = struct {
    arena: std.mem.Allocator,
    io: std.Io,
    /// The `lib/std` of the Zig that builds.
    std_dir: []const u8,
    /// By path; `null` when there is no such file, or it doesn't parse.
    files: std.StringHashMapUnmanaged(?*const File) = .empty,

    /// The file at `path`, read once.
    pub fn open(self: *Index, path: []const u8) error{OutOfMemory}!?*const File {
        if (self.files.get(path)) |known| return known;
        const text = std.Io.Dir.cwd().readFileAllocOptions(self.io, path, self.arena, .unlimited, .of(u8), 0) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                try self.files.put(self.arena, try self.arena.dupe(u8, path), null);
                return null;
            },
        };
        return try self.add(path, text);
    }

    /// The file `path` with the source `text`. One that doesn't parse has no declarations.
    pub fn add(self: *Index, path: []const u8, text: [:0]const u8) error{OutOfMemory}!*const File {
        const own = try self.arena.dupe(u8, path);
        const file = try self.arena.create(File);
        file.* = try read(self.arena, own, text);
        try self.files.put(self.arena, own, file);
        return file;
    }

    /// The file `name` is in an `@import` of `from`: `std`, or a path from the file, from the `src/main` of its project,
    /// from another project (`commons/...`) or from the root.
    pub fn import(self: *Index, from: *const File, name: []const u8) error{OutOfMemory}!?*const File {
        if (std.mem.eql(u8, name, "std")) return self.open(try std.fs.path.join(self.arena, &.{ self.std_dir, "std.zig" }));
        if (!std.mem.endsWith(u8, name, ".zig")) return null;
        const beside = std.fs.path.dirname(from.path) orelse "";
        if (try self.open(try std.fs.path.resolve(self.arena, &.{ beside, name }))) |file| return file;
        if (std.mem.indexOf(u8, from.path, "/src/")) |end| {
            if (try self.open(try std.fs.path.join(self.arena, &.{ from.path[0..end], "src/main", name }))) |file| return file;
            const slash = std.mem.indexOfScalar(u8, name, '/') orelse return null;
            const projects = std.fs.path.dirname(from.path[0..end]) orelse return null;
            return self.open(try std.fs.path.join(self.arena, &.{ projects, name[0..slash], "src/main", name[slash + 1 ..] }));
        }
        return self.open(name);
    }
};

fn read(arena: std.mem.Allocator, path: []const u8, text: [:0]const u8) !File {
    const tree = try Ast.parse(arena, text, .{});
    const count = tree.tokens.len;
    const nodes = try arena.alloc(?Node, count);
    @memset(nodes, null);
    const enclosing = try arena.alloc(?Token, count);
    const closing = try arena.alloc(Token, count);
    var result: File = .{
        .path = path,
        .tree = tree,
        .nodes = nodes,
        .enclosing = enclosing,
        .closing = closing,
        .initialized = .empty,
        .declarations = .empty,
        .containers = &.{},
        .functions = &.{},
    };
    try matchBrackets(arena, &tree, enclosing, closing);
    if (tree.errors.len != 0) return result;

    var containers: std.ArrayList(Span) = .empty;
    var functions: std.ArrayList(Span) = .empty;
    for (1..tree.nodes.len) |position| {
        const node: Node = @fromBackingInt(@intCast(position));
        const tag = tree.nodeTag(node);
        // A function and its prototype have the same main token: the function is the one looked for.
        const main = tree.nodeMainToken(node);
        if (nodes[main] == null or tag == .fn_decl) nodes[main] = node;
        if (tree.fullVarDecl(node)) |declared| {
            if (declared.ast.init_node.unwrap()) |init| try result.initialized.put(arena, tree.firstToken(init) - 1, node);
            try declare(arena, &result, declared.ast.mut_token + 1, .variable, node);
        }
        var pair: [2]Node = undefined;
        if (tree.fullContainerDecl(&pair, node) != null) try containers.append(arena, spanOf(&tree, node));
        if (tag == .fn_decl) {
            try functions.append(arena, spanOf(&tree, node));
            try declareParameters(arena, &result, node);
        }
    }
    result.containers = containers.items;
    result.functions = functions.items;
    return result;
}

fn spanOf(tree: *const Ast, node: Node) Span {
    return .{ .node = node, .start = tree.firstToken(node), .end = tree.lastToken(node) };
}

/// A name is seen in the whole block or container that declares it.
fn declare(arena: std.mem.Allocator, file: *File, name: Token, kind: @FieldType(Declaration, "kind"), node: Node) !void {
    const open = file.enclosing[name];
    try addDeclaration(arena, file, name, .{
        .kind = kind,
        .node = node,
        .start = open orelse 0,
        .end = if (open) |token| file.closing[token] else @intCast(file.tree.tokens.len - 1),
    });
}

fn declareParameters(arena: std.mem.Allocator, file: *File, function: Node) !void {
    var single: [1]Node = undefined;
    const proto = file.tree.fullFnProto(&single, function) orelse return;
    if (proto.name_token) |name| try declare(arena, file, name, .function, function);
    const span = spanOf(&file.tree, function);
    var params = proto.iterate(&file.tree);
    while (params.next()) |param| {
        const name = param.name_token orelse continue;
        const node = param.type_expr orelse continue;
        try addDeclaration(arena, file, name, .{ .kind = .parameter, .node = node, .start = span.start, .end = span.end });
    }
}

fn addDeclaration(arena: std.mem.Allocator, file: *File, name: Token, found: Declaration) !void {
    const entry = try file.declarations.getOrPutValue(arena, file.tree.tokenSlice(name), .empty);
    try entry.value_ptr.append(arena, found);
}

fn matchBrackets(arena: std.mem.Allocator, tree: *const Ast, enclosing: []?Token, closing: []Token) !void {
    var open: std.ArrayList(Token) = .empty;
    @memset(closing, @intCast(tree.tokens.len -| 1));
    for (enclosing, 0..) |*inside, index| {
        const token: Token = @intCast(index);
        const tag = tree.tokenTag(token);
        if (tag == .r_paren or tag == .r_brace or tag == .r_bracket) {
            if (open.pop()) |matched| closing[matched] = token;
        }
        inside.* = open.getLastOrNull();
        if (tag == .l_paren or tag == .l_brace or tag == .l_bracket) try open.append(arena, token);
    }
}

test "finds the names by where they are seen, the members and the only return" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var index: Index = .{ .arena = arena.allocator(), .io = std.testing.io, .std_dir = "" };
    const file = try index.add("a.zig",
        \\const S = struct { a: u8, fn get(b: u8) u8 { return b; } };
        \\fn two(c: bool) u8 { if (c) return 1; return 2; }
        \\fn f() void { var x: u8 = 1; }
        \\fn g() void { x; }
    );
    const last: Token = @intCast(file.tree.tokens.len - 1);
    try std.testing.expect(file.lookup(last, "S") != null);
    try std.testing.expectEqual(null, file.lookup(last, "x"));
    try std.testing.expectEqual(null, file.lookup(last, "get"));

    const container = file.containers[0].node;
    try std.testing.expect(file.field(container, "a") != null);
    try std.testing.expectEqual(null, file.field(container, "get"));
    const get = file.member(container, "get").?;
    try std.testing.expectEqualStrings("b", file.tree.getNodeSource(file.onlyReturn(get).?));
    try std.testing.expectEqual(null, file.onlyReturn(file.lookup(last, "two").?.node));
}

test "a file that is not there is asked for once" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var index: Index = .{ .arena = arena.allocator(), .io = std.testing.io, .std_dir = "" };
    try std.testing.expectEqual(null, try index.open("no/such/file.zig"));
    try std.testing.expect(index.files.contains("no/such/file.zig"));
}
