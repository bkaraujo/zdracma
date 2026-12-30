//! Reads JSON: the methods of `Emitter`, one function for each rule of the grammar.
const std = @import("std");

const Emitter = @import("lang/json/types.zig").Emitter;
const serializer = @import("serializer.zig");

pub fn emit(self: *Emitter, p: serializer.Processor) serializer.Error!void {
    self.position = 0;
    self.depth = .{};
    skipSpace(self);
    if (self.position >= self.source.len) return;
    try value(self, p);
    skipSpace(self);
    if (self.position < self.source.len) return error.Syntax;
}

fn value(self: *Emitter, p: serializer.Processor) serializer.Error!void {
    skipSpace(self);
    switch (peek(self)) {
        '{' => try object(self, p),
        '[' => try array(self, p),
        '"' => try p.scalar(.{ .string = try string(self) }),
        't' => try literal(self, "true", p, .{ .boolean = true }),
        'f' => try literal(self, "false", p, .{ .boolean = false }),
        'n' => try literal(self, "null", p, .null),
        else => try p.scalar(try number(self)),
    }
}

fn object(self: *Emitter, p: serializer.Processor) serializer.Error!void {
    try self.depth.enter();
    defer self.depth.leave();
    try p.startMap();
    self.position += 1;
    if (try closes(self, '}', true)) return p.endMap();
    while (true) {
        skipSpace(self);
        try p.key(try string(self));
        try expect(self, ':');
        try value(self, p);
        if (try closes(self, '}', false)) return p.endMap();
    }
}

fn array(self: *Emitter, p: serializer.Processor) serializer.Error!void {
    try self.depth.enter();
    defer self.depth.leave();
    try p.startList();
    self.position += 1;
    if (try closes(self, ']', true)) return p.endList();
    while (true) {
        try value(self, p);
        if (try closes(self, ']', false)) return p.endList();
    }
}

/// At the start of a container (`first`): whether it is empty. After a member: whether it ends or a comma follows.
fn closes(self: *Emitter, closing: u8, first: bool) serializer.Error!bool {
    skipSpace(self);
    const next = peek(self);
    if (next == closing) {
        self.position += 1;
        return true;
    }
    if (first) return false;
    if (next != ',') return error.Syntax;
    self.position += 1;
    return false;
}

fn string(self: *Emitter) serializer.Error![]const u8 {
    try expect(self, '"');
    const start = self.position;
    while (peek(self) != '"') {
        if (self.position >= self.source.len) return error.Syntax;
        if (peek(self) == '\\') return escaped(self, start);
        self.position += 1;
    }
    defer self.position += 1;
    return self.source[start..self.position];
}

/// The rest of a string that has escapes, decoded.
fn escaped(self: *Emitter, start: usize) serializer.Error![]const u8 {
    var text: std.ArrayList(u8) = .empty;
    try text.appendSlice(self.a, self.source[start..self.position]);
    while (peek(self) != '"') {
        if (self.position >= self.source.len) return error.Syntax;
        const c = self.source[self.position];
        self.position += 1;
        if (c == '\\') try escape(self, &text) else try text.append(self.a, c);
    }
    self.position += 1;
    return text.toOwnedSlice(self.a);
}

fn escape(self: *Emitter, text: *std.ArrayList(u8)) serializer.Error!void {
    const code = peek(self);
    self.position += 1;
    const plain: u8 = switch (code) {
        '"', '\\', '/' => code,
        'n' => '\n',
        'r' => '\r',
        't' => '\t',
        'b' => 8,
        'f' => 12,
        'u' => return unicode(self, text),
        else => return error.Syntax,
    };
    try text.append(self.a, plain);
}

/// `\uXXXX`, with the low surrogate that must follow a high one.
fn unicode(self: *Emitter, text: *std.ArrayList(u8)) serializer.Error!void {
    var code = try hex4(self);
    if (code >= 0xD800 and code < 0xDC00) code = try pair(self, code);
    var buffer: [4]u8 = undefined;
    const size = std.unicode.utf8Encode(code, &buffer) catch return error.Syntax;
    try text.appendSlice(self.a, buffer[0..size]);
}

fn pair(self: *Emitter, high: u21) serializer.Error!u21 {
    if (!std.mem.startsWith(u8, self.source[self.position..], "\\u")) return error.Syntax;
    self.position += 2;
    const low = try hex4(self);
    if (low < 0xDC00 or low > 0xDFFF) return error.Syntax;
    return 0x10000 + ((high - 0xD800) << 10) + (low - 0xDC00);
}

fn hex4(self: *Emitter) serializer.Error!u21 {
    if (self.position + 4 > self.source.len) return error.Syntax;
    const digits = self.source[self.position .. self.position + 4];
    self.position += 4;
    return std.fmt.parseInt(u21, digits, 16) catch error.Syntax;
}

fn literal(self: *Emitter, word: []const u8, p: serializer.Processor, scalar: serializer.Scalar) serializer.Error!void {
    if (!std.mem.startsWith(u8, self.source[self.position..], word)) return error.Syntax;
    self.position += word.len;
    try p.scalar(scalar);
}

fn number(self: *Emitter) serializer.Error!serializer.Scalar {
    const start = self.position;
    var fractional = false;
    while (std.mem.indexOfScalar(u8, "-+.eE0123456789", peek(self)) != null) : (self.position += 1) {
        fractional = fractional or std.mem.indexOfScalar(u8, ".eE", peek(self)) != null;
    }
    const text = self.source[start..self.position];
    if (!fractional) return .{ .int = std.fmt.parseInt(i64, text, 10) catch return error.Syntax };
    return .{ .float = std.fmt.parseFloat(f64, text) catch return error.Syntax };
}

fn expect(self: *Emitter, expected: u8) serializer.Error!void {
    skipSpace(self);
    if (peek(self) != expected) return error.Syntax;
    self.position += 1;
}

fn skipSpace(self: *Emitter) void {
    while (std.ascii.isWhitespace(peek(self))) self.position += 1;
}

/// The byte at the position, or 0 past the end (which no rule above accepts).
fn peek(self: *const Emitter) u8 {
    return if (self.position < self.source.len) self.source[self.position] else 0;
}
