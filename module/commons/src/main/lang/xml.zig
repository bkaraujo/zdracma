//! XML: text to document events and back. Root = document (its name discarded on reading); attributes and child
//! elements become keys (the namespace prefix disappears, `xmlns` attributes are dropped); repeated siblings become a
//! list when the tree is built with `.collect` — a single item is not a list; text next to attributes or children
//! becomes the `value` key; an empty element is null; every scalar is text. A DTD is refused (no external entities).

const std = @import("std");
const Allocator = std.mem.Allocator;

const pipeline = @import("serializer/pipeline.zig");
const printing = @import("serializer/printing.zig");
const events = @import("serializer/processor.zig");
const Error = events.Error;
const Processor = events.Processor;
const tree = @import("serializer/tree.zig");

/// `name` without its prefix, `value` with its entities decoded.
const Attribute = struct { name: []const u8, value: []const u8 };
/// An element inside another, by its name without the prefix.
const Child = struct { name: []const u8, element: Element };
/// An element as read; `text` puts together all the text directly inside it.
const Element = struct { attributes: []const Attribute, children: []const Child, text: []const u8 };

/// XML text as events. `position` says where on `error.Syntax`.
pub const Emitter = struct {
    source: []const u8,
    position: usize = 0,
    a: Allocator,
    depth: events.Depth = .{},

    pub fn emit(self: *Emitter, p: Processor) Error!void {
        self.position = 0;
        self.depth = .{};
        try self.skipMisc();
        if (self.position >= self.source.len) return;
        const root = try self.element();
        try self.skipMisc();
        if (self.position < self.source.len) return error.Syntax;
        try self.send(p, root);
    }

    fn send(self: *Emitter, p: Processor, node: Element) Error!void {
        if (node.attributes.len == 0 and node.children.len == 0) {
            return p.scalar(if (node.text.len == 0) .null else .{ .string = node.text });
        }
        try p.startMap();
        for (node.attributes) |attr| {
            try p.key(attr.name);
            try p.scalar(.{ .string = attr.value });
        }
        for (node.children) |child| {
            try p.key(child.name);
            try self.send(p, child.element);
        }
        const text = std.mem.trim(u8, node.text, &std.ascii.whitespace);
        if (text.len > 0) {
            try p.key("value");
            try p.scalar(.{ .string = text });
        }
        try p.endMap();
    }

    /// One element, from its `<` to the end of its closing tag.
    fn element(self: *Emitter) Error!Element {
        try self.depth.enter();
        defer self.depth.leave();
        try self.expect('<');
        const raw = try self.name();
        var attributes: std.ArrayList(Attribute) = .empty;
        while (try self.attribute(&attributes)) {}
        var children: std.ArrayList(Child) = .empty;
        var text: std.ArrayList(u8) = .empty;
        if (self.take("/>")) return self.finish(attributes, children, text);
        try self.expect('>');
        try self.content(raw, &children, &text);
        return self.finish(attributes, children, text);
    }

    fn finish(self: *Emitter, attributes: std.ArrayList(Attribute), children: std.ArrayList(Child), text: std.ArrayList(u8)) Error!Element {
        var a = attributes;
        var c = children;
        var t = text;
        return .{
            .attributes = try a.toOwnedSlice(self.a),
            .children = try c.toOwnedSlice(self.a),
            .text = try t.toOwnedSlice(self.a),
        };
    }

    /// One attribute, if the tag has more: false at its end (`>` or `/>`).
    fn attribute(self: *Emitter, into: *std.ArrayList(Attribute)) Error!bool {
        self.skipSpace();
        if (self.peek() == '>' or self.peek() == '/') return false;
        const raw = try self.name();
        try self.expect('=');
        const value = try self.quoted();
        if (!std.mem.eql(u8, raw, "xmlns") and !std.mem.startsWith(u8, raw, "xmlns:")) {
            try into.append(self.a, .{ .name = local(raw), .value = value });
        }
        return true;
    }

    /// What lies between the tags, up to and including the closing tag of `open`.
    fn content(self: *Emitter, open: []const u8, children: *std.ArrayList(Child), text: *std.ArrayList(u8)) Error!void {
        while (self.position < self.source.len) {
            if (self.take("</")) return self.closing(open);
            if (self.take("<!--")) try self.skipPast("-->") else if (self.take("<![CDATA[")) try self.cdata(text) else if (self.take("<?")) {
                try self.skipPast("?>");
            } else if (self.peek() == '<') {
                const raw = try self.peekName();
                try children.append(self.a, .{ .name = local(raw), .element = try self.element() });
            } else try self.chars(text);
        }
        return error.Syntax;
    }

    fn closing(self: *Emitter, open: []const u8) Error!void {
        const raw = try self.name();
        if (!std.mem.eql(u8, raw, open)) return error.Syntax;
        self.skipSpace();
        try self.expect('>');
    }

    fn cdata(self: *Emitter, text: *std.ArrayList(u8)) Error!void {
        const start = self.position;
        try self.skipPast("]]>");
        try text.appendSlice(self.a, self.source[start .. self.position - 3]);
    }

    /// Text up to the next `<`, with its entities decoded.
    fn chars(self: *Emitter, text: *std.ArrayList(u8)) Error!void {
        const end = std.mem.indexOfScalarPos(u8, self.source, self.position, '<') orelse self.source.len;
        try self.decode(self.source[self.position..end], text);
        self.position = end;
    }

    fn quoted(self: *Emitter) Error![]const u8 {
        self.skipSpace();
        const quote = self.peek();
        if (quote != '"' and quote != '\'') return error.Syntax;
        const start = self.position + 1;
        const end = std.mem.indexOfScalarPos(u8, self.source, start, quote) orelse return error.Syntax;
        var text: std.ArrayList(u8) = .empty;
        try self.decode(self.source[start..end], &text);
        self.position = end + 1;
        return text.toOwnedSlice(self.a);
    }

    fn decode(self: *Emitter, raw: []const u8, into: *std.ArrayList(u8)) Error!void {
        var at: usize = 0;
        while (std.mem.indexOfScalarPos(u8, raw, at, '&')) |amp| {
            try into.appendSlice(self.a, raw[at..amp]);
            const semi = std.mem.indexOfScalarPos(u8, raw, amp, ';') orelse return error.Syntax;
            try self.entity(raw[amp + 1 .. semi], into);
            at = semi + 1;
        }
        try into.appendSlice(self.a, raw[at..]);
    }

    fn entity(self: *Emitter, word: []const u8, into: *std.ArrayList(u8)) Error!void {
        const named = [_][2][]const u8{ .{ "lt", "<" }, .{ "gt", ">" }, .{ "amp", "&" }, .{ "quot", "\"" }, .{ "apos", "'" } };
        for (named) |pair| {
            if (std.mem.eql(u8, word, pair[0])) return into.appendSlice(self.a, pair[1]);
        }
        if (word.len < 2 or word[0] != '#') return error.Syntax;
        const hex = word[1] == 'x';
        const code = std.fmt.parseInt(u21, word[if (hex) 2 else 1..], if (hex) 16 else 10) catch return error.Syntax;
        var buffer: [4]u8 = undefined;
        const size = std.unicode.utf8Encode(code, &buffer) catch return error.Syntax;
        try into.appendSlice(self.a, buffer[0..size]);
    }

    /// Whitespace, the XML declaration, processing instructions and comments; a DTD is refused.
    fn skipMisc(self: *Emitter) Error!void {
        while (true) {
            self.skipSpace();
            if (self.take("<?")) try self.skipPast("?>") else if (self.take("<!--")) try self.skipPast("-->") else if (self.startsWith("<!")) {
                return error.Syntax;
            } else return;
        }
    }

    fn skipPast(self: *Emitter, end: []const u8) Error!void {
        const at = std.mem.indexOfPos(u8, self.source, self.position, end) orelse return error.Syntax;
        self.position = at + end.len;
    }

    fn name(self: *Emitter) Error![]const u8 {
        self.skipSpace();
        const start = self.position;
        while (isNameChar(self.peek())) self.position += 1;
        if (self.position == start) return error.Syntax;
        return self.source[start..self.position];
    }

    /// The name of the element that starts after the `<` at the position, without consuming it.
    fn peekName(self: *Emitter) Error![]const u8 {
        const before = self.position;
        defer self.position = before;
        self.position += 1;
        return self.name();
    }

    fn expect(self: *Emitter, expected: u8) Error!void {
        self.skipSpace();
        if (self.peek() != expected) return error.Syntax;
        self.position += 1;
    }

    fn take(self: *Emitter, word: []const u8) bool {
        if (!self.startsWith(word)) return false;
        self.position += word.len;
        return true;
    }

    fn startsWith(self: *const Emitter, word: []const u8) bool {
        return std.mem.startsWith(u8, self.source[self.position..], word);
    }

    fn skipSpace(self: *Emitter) void {
        while (std.ascii.isWhitespace(self.peek())) self.position += 1;
    }

    fn peek(self: *const Emitter) u8 {
        return if (self.position < self.source.len) self.source[self.position] else 0;
    }
};

fn isNameChar(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_' or c == '-' or c == '.' or c == ':' or c >= 0x80;
}

/// A qualified name without its namespace prefix.
fn local(raw: []const u8) []const u8 {
    const colon = std.mem.lastIndexOfScalar(u8, raw, ':') orelse return raw;
    return raw[colon + 1 ..];
}

/// Whether `name` can be an element name: a letter, `_` or `:` first, then those and digits, `-` and `.`.
fn validName(name: []const u8) bool {
    if (name.len == 0 or !(std.ascii.isAlphabetic(name[0]) or name[0] == '_' or name[0] >= 0x80)) return false;
    for (name) |c| if (!isNameChar(c) or c == ':') return false;
    return true;
}

/// Document events as XML text: a key is an element (never an attribute), a list under a key repeats the element, a
/// loose list becomes `<item>`; the document sits in `root`. Pretty: indented by two, a text element on one line.
pub const Printer = struct {
    out: printing.Output,
    root: []const u8,
    pretty: bool,
    frames: std.ArrayList(Frame) = .empty,
    started: bool = false,

    /// An open container: a map is an element; a list repeats `name`, inside `wrapper` when it has no key of its own.
    const Frame = struct { name: []const u8, is_list: bool, wrapper: ?[]const u8 = null, key: ?[]const u8 = null, count: usize = 0 };

    pub fn init(a: Allocator, root: []const u8, pretty: bool) Printer {
        return .{ .out = .{ .a = a }, .root = root, .pretty = pretty };
    }

    pub fn text(self: *Printer) Allocator.Error![]u8 {
        return self.out.text.toOwnedSlice(self.out.a);
    }

    pub fn processor(self: *Printer) Processor {
        return .from(self);
    }

    pub fn startMap(self: *Printer) Error!void {
        const name = try self.target();
        try self.open(name);
        try self.frames.append(self.out.a, .{ .name = name, .is_list = false });
    }

    pub fn key(self: *Printer, name: []const u8) Error!void {
        if (!validName(name)) return error.InvalidName;
        const frame = try self.top();
        if (frame.is_list or frame.key != null) return error.OutOfOrder;
        frame.key = name;
    }

    pub fn endMap(self: *Printer) Error!void {
        const frame = try self.top();
        if (frame.is_list or frame.key != null) return error.OutOfOrder;
        try self.close(frame.name, frame.count);
    }

    pub fn startList(self: *Printer) Error!void {
        const wrapped = self.frames.items.len == 0 or self.frames.items[self.frames.items.len - 1].is_list;
        const name = try self.target();
        if (!wrapped) return self.frames.append(self.out.a, .{ .name = name, .is_list = true });
        try self.open(name);
        try self.frames.append(self.out.a, .{ .name = "item", .is_list = true, .wrapper = name });
    }

    pub fn endList(self: *Printer) Error!void {
        const frame = try self.top();
        if (!frame.is_list) return error.OutOfOrder;
        if (frame.wrapper) |wrapper| return self.close(wrapper, frame.count);
        const count = frame.count;
        _ = self.frames.pop();
        // A list with no item writes nothing, and its key does not count as a child.
        if (count == 0) self.frames.items[self.frames.items.len - 1].count -= 1;
    }

    pub fn scalar(self: *Printer, value: events.Scalar) Error!void {
        const name = try self.target();
        try self.line();
        switch (value) {
            .null => try self.out.print("<{s}/>", .{name}),
            .string => |s| try self.leaf(name, s),
            .boolean => |b| try self.leaf(name, if (b) "true" else "false"),
            .int => |i| try self.number(name, "{d}", i),
            .float => |f| try self.number(name, "{d}", f),
        }
    }

    fn number(self: *Printer, name: []const u8, comptime format: []const u8, value: anytype) Error!void {
        try self.out.print("<{s}>" ++ format ++ "</{s}>", .{ name, value, name });
    }

    fn leaf(self: *Printer, name: []const u8, value: []const u8) Error!void {
        try self.out.print("<{s}>", .{name});
        for (value) |c| switch (c) {
            '&' => try self.out.add("&amp;"),
            '<' => try self.out.add("&lt;"),
            '>' => try self.out.add("&gt;"),
            else => try self.out.text.append(self.out.a, c),
        };
        try self.out.print("</{s}>", .{name});
    }

    fn top(self: *Printer) Error!*Frame {
        if (self.frames.items.len == 0) return error.OutOfOrder;
        return &self.frames.items[self.frames.items.len - 1];
    }

    /// The element name of the next value, counting it as a child of the open container.
    fn target(self: *Printer) Error![]const u8 {
        if (self.frames.items.len == 0) {
            if (self.started) return error.OutOfOrder;
            self.started = true;
            return self.root;
        }
        const top_frame = try self.top();
        if (!top_frame.is_list) {
            const name = top_frame.key orelse return error.OutOfOrder;
            top_frame.key = null;
            top_frame.count += 1;
            return name;
        }
        top_frame.count += 1;
        // The items of a list with no wrapper are children of the map that holds the list.
        if (top_frame.wrapper == null) self.frames.items[self.frames.items.len - 2].count += 1;
        return top_frame.name;
    }

    fn open(self: *Printer, name: []const u8) Error!void {
        try self.line();
        try self.out.print("<{s}>", .{name});
    }

    /// Pops the open container: `<x/>` when nothing was written inside, else `</x>` on its own line.
    fn close(self: *Printer, name: []const u8, count: usize) Error!void {
        _ = self.frames.pop();
        if (count == 0) {
            self.out.text.items[self.out.text.items.len - 1] = '/';
            return self.out.add(">");
        }
        try self.line();
        try self.out.print("</{s}>", .{name});
    }

    fn depth(self: *const Printer) usize {
        var elements: usize = 0;
        for (self.frames.items) |frame| elements += @intFromBool(!frame.is_list or frame.wrapper != null);
        return elements;
    }

    fn line(self: *Printer) Error!void {
        if (self.pretty and self.out.text.items.len > 0) try self.out.line(self.depth(), "  ");
    }
};

/// The tree of an XML text, built in `a` (an arena); repeated siblings are lists. Null for an empty text.
pub fn parse(a: Allocator, text: []const u8) Error!?tree.Value {
    var emitter: Emitter = .{ .source = text, .a = a };
    return pipeline.build(a, &emitter, .collect);
}

/// Any value as XML text in the element `root`, owned by the caller (`a` should be an arena).
pub fn write(a: Allocator, value: anytype, root: []const u8, pretty: bool) Error![]u8 {
    var printer = Printer.init(a, root, pretty);
    try pipeline.emitValue(printer.processor(), value);
    return printer.text();
}
