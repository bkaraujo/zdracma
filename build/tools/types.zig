//! The types of the expressions of the sources, as far as the syntax tells them: declarations, imports (of the project
//! and of Zig's `std`), fields, calls and generic functions with a single `return`. It is not the compiler: whatever it
//! can't follow is `.unknown`, and who asks must take that as "it could be anything".
const std = @import("std");
const Ast = std.zig.Ast;
const Node = Ast.Node.Index;
const Token = Ast.TokenIndex;

const sources = @import("build/tools/source_index.zig");
pub const File = sources.File;

/// How many declarations are followed before giving up: they may refer to each other.
const max_depth = 40;

/// A node and the file whose tree it is in.
pub const Ref = struct { file: *const File, node: Node };

/// What is known of the type of an expression. The types inside it live in the arena of the index, or are the constants
/// `unknown` and `value`.
pub const Type = union(enum) {
    unknown,
    /// A number, a `bool`, an error set: nothing to look into.
    value,
    pointer: Pointer,
    array: *const Type,
    optional: *const Type,
    /// An error union, by its payload.
    fallible: *const Type,
    /// A `struct`, `union`, `enum` or `opaque`, or a file.
    container: Ref,

    /// A pointer or a slice; `child` is what it points to, or an item of the slice.
    pub const Pointer = struct { is_const: bool, child: *const Type };

    /// What is left without the optional and the error union.
    pub fn payload(self: Type) Type {
        var result = self;
        while (true) switch (result) {
            .optional, .fallible => |child| result = child.*,
            else => return result,
        };
    }

    /// What a field or a method is looked for in: a pointer is followed once.
    fn target(self: Type) Type {
        return if (self == .pointer) self.pointer.child.* else self;
    }
};

/// What `box` points to for the two types that hold nothing, instead of allocating them.
const unknown: Type = .unknown;
const value: Type = .value;

/// A function and how many of its parameters come before the arguments of the call: the receiver of a method.
pub const Callee = struct { function: Ref, skipped: usize };

/// Finds the types, opening in `index` the files they lead to. `depth` counts the declarations being followed, up to
/// `max_depth`.
pub const Types = struct {
    index: *sources.Index,
    depth: u32 = 0,

    /// The type that the type expression `ref` names.
    pub fn named(self: *Types, ref: Ref) error{OutOfMemory}!Type {
        if (self.depth > max_depth) return .unknown;
        self.depth += 1;
        defer self.depth -= 1;

        const tree = &ref.file.tree;
        const node = ref.node;
        if (tree.fullPtrType(node)) |pointer| {
            const child = try self.box(try self.named(.{ .file = ref.file, .node = pointer.ast.child_type }));
            return .{ .pointer = .{ .is_const = pointer.const_token != null, .child = child } };
        }
        if (tree.fullArrayType(node)) |array| {
            return .{ .array = try self.box(try self.named(.{ .file = ref.file, .node = array.ast.elem_type })) };
        }
        var pair: [2]Node = undefined;
        if (tree.fullContainerDecl(&pair, node) != null) return .{ .container = ref };
        return switch (tree.nodeTag(node)) {
            .optional_type => .{ .optional = try self.box(try self.named(.{ .file = ref.file, .node = tree.nodeData(node).node })) },
            .error_union => .{ .fallible = try self.box(try self.named(.{ .file = ref.file, .node = tree.nodeData(node).node_and_node[1] })) },
            .grouped_expression => self.named(.{ .file = ref.file, .node = tree.nodeData(node).node_and_token[0] }),
            .error_set_decl, .merge_error_sets => .value,
            .identifier => self.namedIdentifier(ref),
            .field_access => self.namedMember(ref),
            .builtin_call_two, .builtin_call_two_comma => self.namedBuiltin(ref),
            .call, .call_comma, .call_one, .call_one_comma => self.generic(ref),
            else => .unknown,
        };
    }

    fn namedIdentifier(self: *Types, ref: Ref) !Type {
        const token = ref.file.tree.nodeMainToken(ref.node);
        const name = ref.file.tree.tokenSlice(token);
        if (std.mem.eql(u8, name, "anyopaque")) return .unknown;
        if (std.zig.isPrimitive(name)) return .value;
        const found = ref.file.lookup(token, name) orelse return .unknown;
        if (found.kind != .variable) return .unknown;
        return self.namedDeclaration(.{ .file = ref.file, .node = found.node });
    }

    fn namedMember(self: *Types, ref: Ref) !Type {
        const left, const name = ref.file.tree.nodeData(ref.node).node_and_token;
        const container = try self.named(.{ .file = ref.file, .node = left });
        if (container != .container) return .unknown;
        const member = container.container.file.member(container.container.node, ref.file.tree.tokenSlice(name)) orelse return .unknown;
        return self.namedDeclaration(.{ .file = container.container.file, .node = member });
    }

    /// The type a `const` gives a name to.
    fn namedDeclaration(self: *Types, ref: Ref) !Type {
        const declared = ref.file.tree.fullVarDecl(ref.node) orelse return .unknown;
        const init = declared.ast.init_node.unwrap() orelse return .unknown;
        return self.named(.{ .file = ref.file, .node = init });
    }

    fn namedBuiltin(self: *Types, ref: Ref) !Type {
        const tree = &ref.file.tree;
        const name = tree.tokenSlice(tree.nodeMainToken(ref.node));
        if (std.mem.eql(u8, name, "@This")) {
            return .{ .container = .{ .file = ref.file, .node = ref.file.containerAt(tree.nodeMainToken(ref.node)) } };
        }
        const argument = tree.nodeData(ref.node).opt_node_and_opt_node[0].unwrap() orelse return .unknown;
        if (std.mem.eql(u8, name, "@TypeOf")) return self.of(.{ .file = ref.file, .node = argument });
        if (!std.mem.eql(u8, name, "@import")) return .unknown;
        const text = std.mem.trim(u8, tree.tokenSlice(tree.nodeMainToken(argument)), "\"");
        const imported = try self.index.import(ref.file, text) orelse return .unknown;
        return .{ .container = .{ .file = imported, .node = .root } };
    }

    /// The type a call to a function that returns `type` gives: what its only `return` names.
    fn generic(self: *Types, ref: Ref) !Type {
        const called = try self.callee(ref) orelse return .unknown;
        const file = called.function.file;
        var single: [1]Node = undefined;
        const proto = file.tree.fullFnProto(&single, called.function.node) orelse return .unknown;
        const result = proto.ast.return_type.unwrap() orelse return .unknown;
        if (!std.mem.eql(u8, file.tree.getNodeSource(result), "type")) return .unknown;
        const returned = file.onlyReturn(called.function.node) orelse return .unknown;
        return self.named(.{ .file = file, .node = returned });
    }

    /// The type of the value of the expression `ref`.
    pub fn of(self: *Types, ref: Ref) error{OutOfMemory}!Type {
        if (self.depth > max_depth) return .unknown;
        self.depth += 1;
        defer self.depth -= 1;

        const tree = &ref.file.tree;
        const node = ref.node;
        var pair: [2]Node = undefined;
        if (tree.fullStructInit(&pair, node)) |init| return self.ofInit(ref, init.ast.type_expr);
        if (tree.fullArrayInit(&pair, node)) |init| return self.ofInit(ref, init.ast.type_expr);
        if (tree.fullSlice(node)) |slice| {
            const sliced = try self.of(.{ .file = ref.file, .node = slice.ast.sliced });
            return switch (sliced) {
                .array => |child| .{ .pointer = .{ .is_const = false, .child = child } },
                .pointer => |pointer| if (pointer.child.* == .array)
                    .{ .pointer = .{ .is_const = pointer.is_const, .child = pointer.child.array } }
                else
                    sliced,
                else => .unknown,
            };
        }
        return switch (tree.nodeTag(node)) {
            .identifier => self.ofIdentifier(ref),
            .field_access => self.ofField(ref),
            .call, .call_comma, .call_one, .call_one_comma => self.ofCall(ref),
            .@"try" => (try self.of(.{ .file = ref.file, .node = tree.nodeData(node).node })).payload(),
            .@"catch", .@"orelse" => (try self.of(.{ .file = ref.file, .node = tree.nodeData(node).node_and_node[0] })).payload(),
            .unwrap_optional => (try self.of(.{ .file = ref.file, .node = tree.nodeData(node).node_and_token[0] })).payload(),
            .grouped_expression => self.of(.{ .file = ref.file, .node = tree.nodeData(node).node_and_token[0] }),
            .deref => (try self.of(.{ .file = ref.file, .node = tree.nodeData(node).node })).target(),
            .array_access => self.element(try self.of(.{ .file = ref.file, .node = tree.nodeData(node).node_and_node[0] })),
            .address_of => .{ .pointer = .{
                .is_const = false,
                .child = try self.box(try self.of(.{ .file = ref.file, .node = tree.nodeData(node).node })),
            } },
            .string_literal, .multiline_string_literal => .{ .pointer = .{ .is_const = true, .child = &value } },
            .number_literal, .char_literal, .enum_literal => .value,
            .builtin_call_two, .builtin_call_two_comma => self.ofBuiltin(ref),
            else => .unknown,
        };
    }

    fn ofInit(self: *Types, ref: Ref, type_expr: Ast.Node.OptionalIndex) !Type {
        if (type_expr.unwrap()) |node| return self.named(.{ .file = ref.file, .node = node });
        return (try self.expected(ref.file, ref.file.tree.firstToken(ref.node))).payload();
    }

    fn ofIdentifier(self: *Types, ref: Ref) !Type {
        const token = ref.file.tree.nodeMainToken(ref.node);
        const found = ref.file.lookup(token, ref.file.tree.tokenSlice(token)) orelse return .unknown;
        return switch (found.kind) {
            .variable => self.ofDeclaration(.{ .file = ref.file, .node = found.node }),
            .parameter => self.named(.{ .file = ref.file, .node = found.node }),
            .function => .unknown,
        };
    }

    /// The type of what a `var` or `const` declares.
    pub fn ofDeclaration(self: *Types, ref: Ref) !Type {
        const declared = ref.file.tree.fullVarDecl(ref.node) orelse return .unknown;
        if (declared.ast.type_node.unwrap()) |node| return self.named(.{ .file = ref.file, .node = node });
        const init = declared.ast.init_node.unwrap() orelse return .unknown;
        return self.of(.{ .file = ref.file, .node = init });
    }

    fn ofField(self: *Types, ref: Ref) !Type {
        const left, const token = ref.file.tree.nodeData(ref.node).node_and_token;
        const name = ref.file.tree.tokenSlice(token);
        const container = try self.named(.{ .file = ref.file, .node = left });
        if (container == .container) {
            const member = container.container.file.member(container.container.node, name) orelse return .unknown;
            return self.ofDeclaration(.{ .file = container.container.file, .node = member });
        }
        return self.field(try self.of(.{ .file = ref.file, .node = left }), name);
    }

    /// The type of the field `name` of a value of type `owner`.
    pub fn field(self: *Types, owner: Type, name: []const u8) !Type {
        const target = owner.target();
        if (target != .container) return .unknown;
        const found = target.container.file.field(target.container.node, name) orelse return .unknown;
        return self.named(.{ .file = target.container.file, .node = found });
    }

    /// The type of an item of `owner`.
    pub fn element(_: *Types, owner: Type) Type {
        return switch (owner) {
            .array => |child| child.*,
            .pointer => |pointer| if (pointer.child.* == .array) pointer.child.array.* else pointer.child.*,
            else => .unknown,
        };
    }

    fn ofCall(self: *Types, ref: Ref) !Type {
        const called = try self.callee(ref) orelse return .unknown;
        return self.resultOf(called.function);
    }

    fn resultOf(self: *Types, called: Ref) !Type {
        const tree = &called.file.tree;
        var single: [1]Node = undefined;
        const proto = tree.fullFnProto(&single, called.node) orelse return .unknown;
        const node = proto.ast.return_type.unwrap() orelse return .unknown;
        const result = try self.named(.{ .file = called.file, .node = node });
        // `!T`, with the errors inferred, is the type `T` after a `!` the tree doesn't keep.
        const inferred = tree.tokenTag(tree.firstToken(node) - 1) == .bang;
        return if (inferred) .{ .fallible = try self.box(result) } else result;
    }

    fn ofBuiltin(self: *Types, ref: Ref) !Type {
        const tree = &ref.file.tree;
        if (!std.mem.eql(u8, tree.tokenSlice(tree.nodeMainToken(ref.node)), "@as")) return .unknown;
        const argument = tree.nodeData(ref.node).opt_node_and_opt_node[0].unwrap() orelse return .unknown;
        return self.named(.{ .file = ref.file, .node = argument });
    }

    /// The function the call `ref` calls.
    pub fn callee(self: *Types, ref: Ref) !?Callee {
        var single: [1]Node = undefined;
        const call = ref.file.tree.fullCall(&single, ref.node) orelse return null;
        return self.function(.{ .file = ref.file, .node = call.ast.fn_expr });
    }

    fn function(self: *Types, ref: Ref) error{OutOfMemory}!?Callee {
        if (self.depth > max_depth) return null;
        self.depth += 1;
        defer self.depth -= 1;

        const tree = &ref.file.tree;
        switch (tree.nodeTag(ref.node)) {
            .identifier => {
                const token = tree.nodeMainToken(ref.node);
                const found = ref.file.lookup(token, tree.tokenSlice(token)) orelse return null;
                if (found.kind == .parameter) return null;
                return self.functionOf(.{ .file = ref.file, .node = found.node });
            },
            .field_access => {
                const left, const token = tree.nodeData(ref.node).node_and_token;
                const space = try self.named(.{ .file = ref.file, .node = left });
                if (space == .container) return self.functionIn(space, tree.tokenSlice(token));
                const owner = try self.of(.{ .file = ref.file, .node = left });
                var found = try self.functionIn(owner.target(), tree.tokenSlice(token)) orelse return null;
                found.skipped = 1;
                return found;
            },
            // `.init(...)`: a function of the type the place expects.
            .enum_literal => {
                const space = try self.expected(ref.file, tree.firstToken(ref.node));
                return self.functionIn(space.payload(), tree.tokenSlice(tree.nodeMainToken(ref.node)));
            },
            else => return null,
        }
    }

    /// The function `name` declared in the container `space`.
    pub fn functionIn(self: *Types, space: Type, name: []const u8) !?Callee {
        if (space != .container) return null;
        const member = space.container.file.member(space.container.node, name) orelse return null;
        return self.functionOf(.{ .file = space.container.file, .node = member });
    }

    /// A declared function, or the one a `const` gives another name to.
    fn functionOf(self: *Types, ref: Ref) !?Callee {
        var single: [1]Node = undefined;
        if (ref.file.tree.fullFnProto(&single, ref.node) != null) return .{ .function = ref, .skipped = 0 };
        const declared = ref.file.tree.fullVarDecl(ref.node) orelse return null;
        const init = declared.ast.init_node.unwrap() orelse return null;
        return self.function(.{ .file = ref.file, .node = init });
    }

    /// The type of the parameter `at` of `function`; `anytype` is `.unknown`.
    pub fn parameter(self: *Types, target: Ref, at: usize) !Type {
        var single: [1]Node = undefined;
        const proto = target.file.tree.fullFnProto(&single, target.node) orelse return .unknown;
        var params = proto.iterate(&target.file.tree);
        var position: usize = 0;
        while (params.next()) |param| : (position += 1) {
            if (position != at) continue;
            return self.named(.{ .file = target.file, .node = param.type_expr orelse return .unknown });
        }
        return .unknown;
    }

    /// The type the place of the expression that starts at `first` asks for: a parameter, a field, a declared variable,
    /// what is assigned or what the function returns.
    pub fn expected(self: *Types, file: *const File, first: Token) error{OutOfMemory}!Type {
        if (self.depth > max_depth or first == 0) return .unknown;
        self.depth += 1;
        defer self.depth -= 1;

        const tree = &file.tree;
        switch (tree.tokenTag(first - 1)) {
            .l_paren, .comma, .l_brace => return self.expectedInside(file, first),
            .equal => return self.expectedAfterEqual(file, first),
            .ampersand => {
                const node = file.at(first - 1) orelse return .unknown;
                if (tree.nodeTag(node) != .address_of) return .unknown;
                const outer = (try self.expected(file, first - 1)).payload();
                // `&.{ ... }` where a slice is expected is an array of its items.
                return if (outer == .pointer) .{ .array = outer.pointer.child } else .unknown;
            },
            .keyword_return => {
                const node = file.functionAt(first) orelse return .unknown;
                return self.resultOf(.{ .file = file, .node = node });
            },
            else => return .unknown,
        }
    }

    /// The type of an argument or of an item of an array.
    fn expectedInside(self: *Types, file: *const File, first: Token) !Type {
        const tree = &file.tree;
        const open = file.enclosing[first] orelse return .unknown;
        const node = file.at(open) orelse return .unknown;
        var single: [1]Node = undefined;
        if (tree.fullCall(&single, node)) |call| {
            const at = for (call.ast.params, 0..) |param, at| {
                if (tree.firstToken(param) == first) break at;
            } else return .unknown;
            const called = try self.callee(.{ .file = file, .node = node }) orelse return .unknown;
            return self.parameter(called.function, at + called.skipped);
        }
        var pair: [2]Node = undefined;
        if (tree.fullArrayInit(&pair, node) == null) return .unknown;
        return self.element(try self.of(.{ .file = file, .node = node }));
    }

    fn expectedAfterEqual(self: *Types, file: *const File, first: Token) !Type {
        const tree = &file.tree;
        const equal = first - 1;
        if (file.at(equal)) |node| {
            if (tree.nodeTag(node) != .assign) return .unknown;
            return self.of(.{ .file = file, .node = tree.nodeData(node).node_and_node[0] });
        }
        if (file.initialized.get(equal)) |node| {
            const declared = tree.fullVarDecl(node) orelse return .unknown;
            return self.named(.{ .file = file, .node = declared.ast.type_node.unwrap() orelse return .unknown });
        }
        if (equal < 2 or tree.tokenTag(equal - 2) != .period) return .unknown;
        const node = file.at(file.enclosing[first] orelse return .unknown) orelse return .unknown;
        var pair: [2]Node = undefined;
        if (tree.fullStructInit(&pair, node) == null) return .unknown;
        return self.field(try self.of(.{ .file = file, .node = node }), tree.tokenSlice(equal - 1));
    }

    fn box(self: *Types, found: Type) !*const Type {
        switch (found) {
            .unknown => return &unknown,
            .value => return &value,
            else => {},
        }
        const result = try self.index.arena.create(Type);
        result.* = found;
        return result;
    }
};

test "follows declarations, fields, methods, generics and the type a place expects" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var index: sources.Index = .{ .arena = arena.allocator(), .io = std.testing.io, .std_dir = "" };
    const file = try index.add("a.zig",
        \\const Box = struct {
        \\    items: []const u8,
        \\    next: ?*Box,
        \\    fn init(items: []const u8) !Box { return .{ .items = items, .next = null }; }
        \\    fn look(self: *const Box) [2]u8 { return self.items[0..2].*; }
        \\};
        \\fn List(comptime T: type) type { return struct { all: []T }; }
        \\fn use(given: Box) void {
        \\    const a = try Box.init("");
        \\    const b = a.items;
        \\    const c = a.next.?;
        \\    const d = given.look();
        \\    const e: List(u8) = .{ .all = &.{} };
        \\    const f = e.all;
        \\    const g = missing.thing();
        \\}
    );
    var types: Types = .{ .index = &index };
    var found: [7]std.meta.Tag(Type) = undefined;
    for ("abcdefg", &found) |name, *tag| {
        const node = file.lookup(@intCast(file.tree.tokens.len - 3), &.{name}).?.node;
        tag.* = try types.ofDeclaration(.{ .file = file, .node = node });
    }
    const wanted = [_]std.meta.Tag(Type){ .container, .pointer, .pointer, .array, .container, .pointer, .unknown };
    try std.testing.expectEqualSlices(std.meta.Tag(Type), &wanted, &found);
}
