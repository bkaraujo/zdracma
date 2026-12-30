//! Makes the nodes of a page: the methods of `Builder`, and the functions of its tags.
const std = @import("std");
const Allocator = std.mem.Allocator;

const names = @import("lang/html/names.zig");
const types = @import("lang/html/types.zig");
const Attribute = types.Attribute;
const Builder = types.Builder;
const Error = types.Error;
const Node = types.Node;
const printing = @import("serializer/printing.zig");

pub fn init(memory: Allocator) Builder {
    return .{ .allocator = memory };
}

/// `doctype` and the rendered `root`, owned by the caller (`a` should be an arena).
pub fn document(self: *Builder, dialect: types.Dialect, root: Node) Error![]u8 {
    var out: printing.Output = .{ .a = self.allocator };
    try out.add(dialect.doctype());
    return finish(self, &out, root);
}

pub fn render(self: *Builder, node: Node) Error![]u8 {
    var out: printing.Output = .{ .a = self.allocator };
    return finish(self, &out, node);
}

fn finish(self: *Builder, out: *printing.Output, node: Node) Error![]u8 {
    if (self.failed) |err| return err;
    try node.into(out);
    return out.text.toOwnedSlice(self.allocator);
}

/// `first` and `second` joined, in the builder's memory.
pub fn concat(self: *Builder, first: []const u8, second: []const u8) []const u8 {
    return std.mem.concat(self.allocator, u8, &.{ first, second }) catch {
        self.record(error.OutOfMemory);
        return "";
    };
}

pub fn text(self: *Builder, content: []const u8) Node {
    _ = self;
    return .{ .text = content };
}

/// Markup as it is. Never with external data.
pub fn raw(self: *Builder, markup: []const u8) Node {
    _ = self;
    return .{ .raw = markup };
}

/// Inline `<script>`: not escaped, and refused when it holds `</script`.
pub fn scriptText(self: *Builder, js: []const u8) Node {
    return inlineCode(self, "script", js);
}

/// Inline `<style>`: not escaped, and refused when it holds `</style`.
pub fn styleText(self: *Builder, css: []const u8) Node {
    return inlineCode(self, "style", css);
}

fn inlineCode(self: *Builder, comptime tag_name: []const u8, program: []const u8) Node {
    if (std.ascii.findIgnoreCase(program, "</" ++ tag_name) != null) return fail(self, error.InvalidName);
    return self.element(tag_name, .{Node{ .raw = program }});
}

pub fn fragment(self: *Builder, content: anytype) Node {
    const parts = collect(self, content);
    return .{ .fragment = parts.children };
}

/// One node per item: `b.each(items, row)`, with `row(*Builder, item) Node`.
pub fn each(self: *Builder, items: anytype, make: anytype) Node {
    var nodes: std.ArrayList(Node) = .empty;
    for (items) |item| nodes.append(self.allocator, make(self, item)) catch return fail(self, error.OutOfMemory);
    return .{ .fragment = nodes.items };
}

/// `node` when `condition`, else nothing.
pub fn when(self: *Builder, condition: bool, node: Node) Node {
    _ = self;
    return if (condition) node else .{ .fragment = &.{} };
}

/// An element whose tag comes at run time: `error.InvalidName` on render when it is not a tag name.
pub fn element(self: *Builder, tag_name: []const u8, content: anytype) Node {
    if (!names.isTag(tag_name)) return fail(self, error.InvalidName);
    const parts = collect(self, content);
    return .{ .element = .{ .tag = tag_name, .attributes = parts.attributes, .children = parts.children } };
}

/// An attribute whose name comes at run time.
pub fn dynamicAttr(self: *Builder, attribute_name: []const u8, text_value: ?[]const u8) Attribute {
    if (!names.isAttribute(attribute_name)) {
        _ = fail(self, error.InvalidName);
        return .{ .name = "x" };
    }
    return .{ .name = attribute_name, .value = text_value };
}

fn fail(self: *Builder, err: Error) Node {
    self.record(err);
    return .{ .fragment = &.{} };
}

/// Keeps the first failure only.
pub fn record(self: *Builder, err: Error) void {
    if (self.failed == null) self.failed = err;
}

fn collect(self: *Builder, content: anytype) types.Parts {
    var attributes: std.ArrayList(Attribute) = .empty;
    var children: std.ArrayList(Node) = .empty;
    inline for (@typeInfo(@TypeOf(content)).@"struct".field_names) |field| {
        add(self, &attributes, &children, @field(content, field)) catch {
            self.record(error.OutOfMemory);
            return .{ .attributes = &.{}, .children = &.{} };
        };
    }
    return .{ .attributes = attributes.items, .children = children.items };
}

fn add(self: *Builder, attributes: *std.ArrayList(Attribute), children: *std.ArrayList(Node), item: anytype) Allocator.Error!void {
    switch (@TypeOf(item)) {
        Attribute => try attributes.append(self.allocator, item),
        Node => try children.append(self.allocator, item),
        []const Node, []Node => try children.appendSlice(self.allocator, item),
        else => @compileError("an element takes attributes and nodes, not " ++ @typeName(@TypeOf(item))),
    }
}

/// A function that builds the element `tag_name`, which is checked at compile time.
pub fn tagFn(comptime tag_name: []const u8) type {
    if (comptime !names.isTag(tag_name)) @compileError("invalid tag name: " ++ tag_name);
    return struct {
        pub fn call(b: *Builder, content: anytype) Node {
            return b.element(tag_name, content);
        }
    };
}
