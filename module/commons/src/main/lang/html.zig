//! A typed HTML DSL: a `Builder` makes `Node`s, rendering escapes every text and attribute value, and only `raw` is
//! written as it is. Tag and attribute names are written unescaped, so they are checked: at compile time when they are
//! literals (every tag function and attribute below), at run time for `Builder.element` and `Builder.attr`, which
//! fail with `error.InvalidName`. Void elements (the union of HTML 4 and 5) have no children and no closing tag.
//!
//! The builder keeps the first failure and goes on with empty nodes, so a page is written without `try` on every node:
//! `b.div(.{ cls("box"), b.text("hi") })`; `Builder.render` reports the failure.

const std = @import("std");
const Allocator = std.mem.Allocator;

const printing = @import("serializer/printing.zig");

/// `InvalidName`: a tag or attribute that is not a valid name, or inline code that would close its own element.
pub const Error = error{ OutOfMemory, InvalidName };

/// An attribute; a null value renders a boolean attribute (`disabled`).
pub const Attribute = struct { name: []const u8, value: ?[]const u8 = null };

/// A piece of a page. It does not copy the texts it points to: they have to live until the page is rendered.
pub const Node = union(enum) {
    element: Element,
    text: []const u8,
    fragment: []const Node,
    /// Markup written without escaping: reviewed markup only, never data.
    raw: []const u8,

    /// `tag` and the names of the attributes are written unescaped: `Builder` checks them.
    pub const Element = struct { tag: []const u8, attributes: []const Attribute, children: []const Node };

    const void_tags = [_][]const u8{
        "area", "base",  "basefont", "br",    "col",   "embed", "frame", "hr", "img",
        "input", "isindex", "link",  "meta", "param", "source", "track", "wbr",
    };

    pub fn into(self: Node, out: *printing.Output) Allocator.Error!void {
        switch (self) {
            .text => |t| try escape(out, t),
            .raw => |r| try out.add(r),
            .fragment => |nodes| for (nodes) |node| try node.into(out),
            .element => |e| try intoElement(out, e),
        }
    }
};

fn intoElement(out: *printing.Output, e: Node.Element) Allocator.Error!void {
    try out.print("<{s}", .{e.tag});
    for (e.attributes) |attribute| {
        try out.print(" {s}", .{attribute.name});
        const value = attribute.value orelse continue;
        try out.add("=\"");
        try escape(out, value);
        try out.add("\"");
    }
    try out.add(">");
    for (Node.void_tags) |void_tag| if (std.mem.eql(u8, void_tag, e.tag)) return;
    for (e.children) |child| try child.into(out);
    try out.print("</{s}>", .{e.tag});
}

/// `& < > " '` as entities, the same for text and (double-quoted) attribute values.
fn escape(out: *printing.Output, text: []const u8) Allocator.Error!void {
    for (text) |c| switch (c) {
        '&' => try out.add("&amp;"),
        '<' => try out.add("&lt;"),
        '>' => try out.add("&gt;"),
        '"' => try out.add("&quot;"),
        '\'' => try out.add("&#39;"),
        else => try out.text.append(out.a, c),
    };
}

/// `[A-Za-z][A-Za-z0-9-]*`
pub fn isTag(name: []const u8) bool {
    if (name.len == 0 or !std.ascii.isAlphabetic(name[0])) return false;
    for (name[1..]) |c| if (!std.ascii.isAlphanumeric(c) and c != '-') return false;
    return true;
}

/// `[A-Za-z_:@][A-Za-z0-9_:.@-]*`: space, `=`, quotes, `<`, `>` and `/` would inject markup.
pub fn isAttribute(name: []const u8) bool {
    if (name.len == 0 or !(std.ascii.isAlphabetic(name[0]) or std.mem.indexOfScalar(u8, "_:@", name[0]) != null)) return false;
    for (name[1..]) |c| if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(u8, "_:.@-", c) == null) return false;
    return true;
}

/// An attribute with a literal name, checked at compile time.
pub fn attr(comptime name: []const u8, value: []const u8) Attribute {
    if (comptime !isAttribute(name)) @compileError("invalid attribute name: " ++ name);
    return .{ .name = name, .value = value };
}

/// A boolean attribute with a literal name.
pub fn flag(comptime name: []const u8) Attribute {
    if (comptime !isAttribute(name)) @compileError("invalid attribute name: " ++ name);
    return .{ .name = name };
}

pub fn id(value: []const u8) Attribute {
    return attr("id", value);
}

/// `class`
pub fn cls(value: []const u8) Attribute {
    return attr("class", value);
}

pub fn href(value: []const u8) Attribute {
    return attr("href", value);
}

pub fn src(value: []const u8) Attribute {
    return attr("src", value);
}

pub fn named(text: []const u8) Attribute {
    return attr("name", text);
}

pub fn valued(text: []const u8) Attribute {
    return attr("value", text);
}

pub fn kind(text: []const u8) Attribute {
    return attr("type", text);
}

/// `for`
pub fn htmlFor(text: []const u8) Attribute {
    return attr("for", text);
}

/// `title`, the tooltip (the element is `Builder.title`).
pub fn tooltip(text: []const u8) Attribute {
    return attr("title", text);
}

pub fn lang(text: []const u8) Attribute {
    return attr("lang", text);
}

pub fn action(url: []const u8) Attribute {
    return attr("action", url);
}

pub fn method(text: []const u8) Attribute {
    return attr("method", text);
}

pub fn rel(text: []const u8) Attribute {
    return attr("rel", text);
}

pub fn placeholder(text: []const u8) Attribute {
    return attr("placeholder", text);
}

/// `data-<suffix>`, HTML 5.
pub fn data(comptime suffix: []const u8, text: []const u8) Attribute {
    return attr("data-" ++ suffix, text);
}

/// `disabled`: a control that can't be used and is not submitted.
pub const disabled = flag("disabled");
/// `required`: a field the form is not submitted without.
pub const required = flag("required");
/// `checked`: a checkbox or radio button that starts marked.
pub const checked = flag("checked");
/// `selected`: the `option` that starts chosen.
pub const selected = flag("selected");
/// `readonly`: a field that can't be changed but is submitted.
pub const readonly = flag("readonly");
/// `hidden`: an element that is not shown.
pub const hidden = flag("hidden");

/// The HTML version a page is written for: its doctype and the way the charset is declared.
pub const Dialect = enum {
    html4,
    html5,

    /// `<meta>` that declares the charset.
    pub fn metaCharset(self: Dialect, b: *Builder, charset: []const u8) Node {
        return switch (self) {
            .html5 => b.meta(.{attr("charset", charset)}),
            .html4 => b.meta(.{ attr("http-equiv", "Content-Type"), attr("content", b.concat("text/html; charset=", charset)) }),
        };
    }

    pub fn doctype(self: Dialect) []const u8 {
        return switch (self) {
            .html5 => "<!DOCTYPE html>",
            .html4 => "<!DOCTYPE HTML PUBLIC \"-//W3C//DTD HTML 4.01//EN\" \"http://www.w3.org/TR/html4/strict.dtd\">",
        };
    }
};

/// Makes the nodes of a page, in the memory of `allocator`: it frees none of them, so that should be an arena.
pub const Builder = struct {
    allocator: Allocator,
    /// The first failure; later nodes are empty.
    failed: ?Error = null,

    pub fn init(memory: Allocator) Builder {
        return .{ .allocator = memory };
    }

    /// `doctype` and the rendered `root`, owned by the caller (`a` should be an arena).
    pub fn document(self: *Builder, dialect: Dialect, root: Node) Error![]u8 {
        var out: printing.Output = .{ .a = self.allocator };
        try out.add(dialect.doctype());
        return self.finish(&out, root);
    }

    pub fn render(self: *Builder, node: Node) Error![]u8 {
        var out: printing.Output = .{ .a = self.allocator };
        return self.finish(&out, node);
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
        return self.inlineCode("script", js);
    }

    /// Inline `<style>`: not escaped, and refused when it holds `</style`.
    pub fn styleText(self: *Builder, css: []const u8) Node {
        return self.inlineCode("style", css);
    }

    fn inlineCode(self: *Builder, comptime tag_name: []const u8, program: []const u8) Node {
        if (std.ascii.findIgnoreCase(program, "</" ++ tag_name) != null) return self.fail(error.InvalidName);
        return self.element(tag_name, .{Node{ .raw = program }});
    }

    pub fn fragment(self: *Builder, content: anytype) Node {
        const parts = self.collect(content);
        return .{ .fragment = parts.children };
    }

    /// One node per item: `b.each(items, row)`, with `row(*Builder, item) Node`.
    pub fn each(self: *Builder, items: anytype, make: anytype) Node {
        var nodes: std.ArrayList(Node) = .empty;
        for (items) |item| nodes.append(self.allocator, make(self, item)) catch return self.fail(error.OutOfMemory);
        return .{ .fragment = nodes.items };
    }

    /// `node` when `condition`, else nothing.
    pub fn when(self: *Builder, condition: bool, node: Node) Node {
        _ = self;
        return if (condition) node else .{ .fragment = &.{} };
    }

    /// An element whose tag comes at run time: `error.InvalidName` on render when it is not a tag name.
    pub fn element(self: *Builder, tag_name: []const u8, content: anytype) Node {
        if (!isTag(tag_name)) return self.fail(error.InvalidName);
        const parts = self.collect(content);
        return .{ .element = .{ .tag = tag_name, .attributes = parts.attributes, .children = parts.children } };
    }

    /// An attribute whose name comes at run time.
    pub fn dynamicAttr(self: *Builder, attribute_name: []const u8, text_value: ?[]const u8) Attribute {
        if (!isAttribute(attribute_name)) {
            _ = self.fail(error.InvalidName);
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

    /// The content given to an element, its attributes apart from its children.
    const Parts = struct { attributes: []const Attribute, children: []const Node };

    fn collect(self: *Builder, content: anytype) Parts {
        var attributes: std.ArrayList(Attribute) = .empty;
        var children: std.ArrayList(Node) = .empty;
        inline for (@typeInfo(@TypeOf(content)).@"struct".field_names) |field| {
            self.add(&attributes, &children, @field(content, field)) catch {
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


    pub const a = tagFn("a").call;
    pub const abbr = tagFn("abbr").call;
    pub const acronym = tagFn("acronym").call;
    pub const address = tagFn("address").call;
    pub const area = tagFn("area").call;
    pub const article = tagFn("article").call;
    pub const aside = tagFn("aside").call;
    pub const audio = tagFn("audio").call;
    pub const b = tagFn("b").call;
    pub const base = tagFn("base").call;
    pub const bdo = tagFn("bdo").call;
    pub const big = tagFn("big").call;
    pub const blockquote = tagFn("blockquote").call;
    pub const body = tagFn("body").call;
    pub const br = tagFn("br").call;
    pub const button = tagFn("button").call;
    pub const canvas = tagFn("canvas").call;
    pub const caption = tagFn("caption").call;
    pub const cite = tagFn("cite").call;
    pub const code = tagFn("code").call;
    pub const col = tagFn("col").call;
    pub const colgroup = tagFn("colgroup").call;
    pub const dd = tagFn("dd").call;
    pub const del = tagFn("del").call;
    pub const details = tagFn("details").call;
    pub const dfn = tagFn("dfn").call;
    pub const dialog = tagFn("dialog").call;
    pub const div = tagFn("div").call;
    pub const dl = tagFn("dl").call;
    pub const dt = tagFn("dt").call;
    pub const em = tagFn("em").call;
    pub const embed = tagFn("embed").call;
    pub const fieldset = tagFn("fieldset").call;
    pub const figcaption = tagFn("figcaption").call;
    pub const figure = tagFn("figure").call;
    pub const footer = tagFn("footer").call;
    pub const form = tagFn("form").call;
    pub const h1 = tagFn("h1").call;
    pub const h2 = tagFn("h2").call;
    pub const h3 = tagFn("h3").call;
    pub const h4 = tagFn("h4").call;
    pub const h5 = tagFn("h5").call;
    pub const h6 = tagFn("h6").call;
    pub const head = tagFn("head").call;
    pub const header = tagFn("header").call;
    pub const hr = tagFn("hr").call;
    pub const html = tagFn("html").call;
    pub const i = tagFn("i").call;
    pub const iframe = tagFn("iframe").call;
    pub const img = tagFn("img").call;
    pub const input = tagFn("input").call;
    pub const ins = tagFn("ins").call;
    pub const kbd = tagFn("kbd").call;
    pub const label = tagFn("label").call;
    pub const legend = tagFn("legend").call;
    pub const li = tagFn("li").call;
    pub const link = tagFn("link").call;
    pub const main = tagFn("main").call;
    pub const map = tagFn("map").call;
    pub const mark = tagFn("mark").call;
    pub const menu = tagFn("menu").call;
    pub const meta = tagFn("meta").call;
    pub const meter = tagFn("meter").call;
    pub const nav = tagFn("nav").call;
    pub const noscript = tagFn("noscript").call;
    pub const object = tagFn("object").call;
    pub const ol = tagFn("ol").call;
    pub const optgroup = tagFn("optgroup").call;
    pub const option = tagFn("option").call;
    pub const output = tagFn("output").call;
    pub const p = tagFn("p").call;
    pub const param = tagFn("param").call;
    pub const picture = tagFn("picture").call;
    pub const pre = tagFn("pre").call;
    pub const progress = tagFn("progress").call;
    pub const q = tagFn("q").call;
    pub const rp = tagFn("rp").call;
    pub const rt = tagFn("rt").call;
    pub const ruby = tagFn("ruby").call;
    pub const s = tagFn("s").call;
    pub const samp = tagFn("samp").call;
    pub const script = tagFn("script").call;
    pub const section = tagFn("section").call;
    pub const select = tagFn("select").call;
    pub const slot = tagFn("slot").call;
    pub const small = tagFn("small").call;
    pub const source = tagFn("source").call;
    pub const span = tagFn("span").call;
    pub const strong = tagFn("strong").call;
    pub const style = tagFn("style").call;
    pub const sub = tagFn("sub").call;
    pub const summary = tagFn("summary").call;
    pub const sup = tagFn("sup").call;
    pub const table = tagFn("table").call;
    pub const tbody = tagFn("tbody").call;
    pub const td = tagFn("td").call;
    pub const template = tagFn("template").call;
    pub const textarea = tagFn("textarea").call;
    pub const tfoot = tagFn("tfoot").call;
    pub const th = tagFn("th").call;
    pub const thead = tagFn("thead").call;
    pub const time = tagFn("time").call;
    pub const title = tagFn("title").call;
    pub const tr = tagFn("tr").call;
    pub const track = tagFn("track").call;
    pub const tt = tagFn("tt").call;
    pub const u = tagFn("u").call;
    pub const ul = tagFn("ul").call;
    pub const @"var" = tagFn("var").call;
    pub const video = tagFn("video").call;
    pub const wbr = tagFn("wbr").call;
};

/// A function that builds the element `name`; `name` is checked at compile time.
fn tagFn(comptime tag_name: []const u8) type {
    if (comptime !isTag(tag_name)) @compileError("invalid tag name: " ++ tag_name);
    return struct {
        pub fn call(b: *Builder, content: anytype) Node {
            return b.element(tag_name, content);
        }
    };
}
