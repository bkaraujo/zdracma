//! Reads XML: the methods of `Emitter`. The elements are read whole and then sent as events.
const std = @import("std");

const names = @import("lang/xml/names.zig");
const types = @import("lang/xml/types.zig");
const Attribute = types.Attribute;
const Child = types.Child;
const Element = types.Element;
const Emitter = types.Emitter;
const serializer = @import("serializer.zig");

pub fn emit(self: *Emitter, p: serializer.Processor) serializer.Error!void {
    self.position = 0;
    self.depth = .{};
    try skipMisc(self);
    if (self.position >= self.source.len) return;
    const root = try element(self);
    try skipMisc(self);
    if (self.position < self.source.len) return error.Syntax;
    try send(p, root);
}

fn send(p: serializer.Processor, node: Element) serializer.Error!void {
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
        try send(p, child.element);
    }
    const text = std.mem.trim(u8, node.text, &std.ascii.whitespace);
    if (text.len > 0) {
        try p.key("value");
        try p.scalar(.{ .string = text });
    }
    try p.endMap();
}

/// One element, from its `<` to the end of its closing tag.
fn element(self: *Emitter) serializer.Error!Element {
    try self.depth.enter();
    defer self.depth.leave();
    try expect(self, '<');
    const raw = try name(self);
    var attributes: std.ArrayList(Attribute) = .empty;
    while (try attribute(self, &attributes)) {}
    var children: std.ArrayList(Child) = .empty;
    var text: std.ArrayList(u8) = .empty;
    if (take(self, "/>")) return finish(self, attributes, children, text);
    try expect(self, '>');
    try content(self, raw, &children, &text);
    return finish(self, attributes, children, text);
}

fn finish(self: *Emitter, attributes: std.ArrayList(Attribute), children: std.ArrayList(Child), text: std.ArrayList(u8)) serializer.Error!Element {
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
fn attribute(self: *Emitter, into: *std.ArrayList(Attribute)) serializer.Error!bool {
    skipSpace(self);
    if (peek(self) == '>' or peek(self) == '/') return false;
    const raw = try name(self);
    try expect(self, '=');
    const value = try quoted(self);
    if (!std.mem.eql(u8, raw, "xmlns") and !std.mem.startsWith(u8, raw, "xmlns:")) {
        try into.append(self.a, .{ .name = names.local(raw), .value = value });
    }
    return true;
}

/// What lies between the tags, up to and including the closing tag of `open`.
fn content(self: *Emitter, open: []const u8, children: *std.ArrayList(Child), text: *std.ArrayList(u8)) serializer.Error!void {
    while (self.position < self.source.len) {
        if (take(self, "</")) return closing(self, open);
        if (take(self, "<!--")) try skipPast(self, "-->") else if (take(self, "<![CDATA[")) try cdata(self, text) else if (take(self, "<?")) {
            try skipPast(self, "?>");
        } else if (peek(self) == '<') {
            const raw = try peekName(self);
            try children.append(self.a, .{ .name = names.local(raw), .element = try element(self) });
        } else try chars(self, text);
    }
    return error.Syntax;
}

fn closing(self: *Emitter, open: []const u8) serializer.Error!void {
    const raw = try name(self);
    if (!std.mem.eql(u8, raw, open)) return error.Syntax;
    skipSpace(self);
    try expect(self, '>');
}

fn cdata(self: *Emitter, text: *std.ArrayList(u8)) serializer.Error!void {
    const start = self.position;
    try skipPast(self, "]]>");
    try text.appendSlice(self.a, self.source[start .. self.position - 3]);
}

/// Text up to the next `<`, with its entities decoded.
fn chars(self: *Emitter, text: *std.ArrayList(u8)) serializer.Error!void {
    const end = std.mem.indexOfScalarPos(u8, self.source, self.position, '<') orelse self.source.len;
    try decode(self, self.source[self.position..end], text);
    self.position = end;
}

fn quoted(self: *Emitter) serializer.Error![]const u8 {
    skipSpace(self);
    const quote = peek(self);
    if (quote != '"' and quote != '\'') return error.Syntax;
    const start = self.position + 1;
    const end = std.mem.indexOfScalarPos(u8, self.source, start, quote) orelse return error.Syntax;
    var text: std.ArrayList(u8) = .empty;
    try decode(self, self.source[start..end], &text);
    self.position = end + 1;
    return text.toOwnedSlice(self.a);
}

fn decode(self: *Emitter, raw: []const u8, into: *std.ArrayList(u8)) serializer.Error!void {
    var at: usize = 0;
    while (std.mem.indexOfScalarPos(u8, raw, at, '&')) |amp| {
        try into.appendSlice(self.a, raw[at..amp]);
        const semi = std.mem.indexOfScalarPos(u8, raw, amp, ';') orelse return error.Syntax;
        try entity(self, raw[amp + 1 .. semi], into);
        at = semi + 1;
    }
    try into.appendSlice(self.a, raw[at..]);
}

fn entity(self: *Emitter, word: []const u8, into: *std.ArrayList(u8)) serializer.Error!void {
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
fn skipMisc(self: *Emitter) serializer.Error!void {
    while (true) {
        skipSpace(self);
        if (take(self, "<?")) try skipPast(self, "?>") else if (take(self, "<!--")) try skipPast(self, "-->") else if (startsWith(self, "<!")) {
            return error.Syntax;
        } else return;
    }
}

fn skipPast(self: *Emitter, end: []const u8) serializer.Error!void {
    const at = std.mem.indexOfPos(u8, self.source, self.position, end) orelse return error.Syntax;
    self.position = at + end.len;
}

fn name(self: *Emitter) serializer.Error![]const u8 {
    skipSpace(self);
    const start = self.position;
    while (names.isNameChar(peek(self))) self.position += 1;
    if (self.position == start) return error.Syntax;
    return self.source[start..self.position];
}

/// The name of the element that starts after the `<` at the position, without consuming it.
fn peekName(self: *Emitter) serializer.Error![]const u8 {
    const before = self.position;
    defer self.position = before;
    self.position += 1;
    return name(self);
}

fn expect(self: *Emitter, expected: u8) serializer.Error!void {
    skipSpace(self);
    if (peek(self) != expected) return error.Syntax;
    self.position += 1;
}

fn take(self: *Emitter, word: []const u8) bool {
    if (!startsWith(self, word)) return false;
    self.position += word.len;
    return true;
}

fn startsWith(self: *const Emitter, word: []const u8) bool {
    return std.mem.startsWith(u8, self.source[self.position..], word);
}

fn skipSpace(self: *Emitter) void {
    while (std.ascii.isWhitespace(peek(self))) self.position += 1;
}

fn peek(self: *const Emitter) u8 {
    return if (self.position < self.source.len) self.source[self.position] else 0;
}
