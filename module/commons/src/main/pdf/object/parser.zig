//! The syntax of the objects of a PDF (ISO 32000-1, 7.3).
const std = @import("std");

const characters = @import("pdf/object/characters.zig");
const types = @import("pdf/object/types.zig");
const Error = types.Error;
const Parser = types.Parser;
const Value = types.Value;

/// Deeper than this is not a document.
const depth_max = 64;

pub fn done(self: *Parser) bool {
    self.skip();
    return self.pos >= self.bytes.len;
}

/// Spaces and comments.
pub fn skip(self: *Parser) void {
    while (self.pos < self.bytes.len) {
        const c = self.bytes[self.pos];
        if (c == '%') {
            self.pos = std.mem.findAnyPos(u8, self.bytes, self.pos, "\r\n") orelse self.bytes.len;
        } else if (characters.isSpace(c)) {
            self.pos += 1;
        } else return;
    }
}

/// Takes `expected` if it is next.
pub fn take(self: *Parser, expected: []const u8) bool {
    self.skip();
    if (!std.mem.startsWith(u8, self.bytes[self.pos..], expected)) return false;
    self.pos += expected.len;
    return true;
}

pub fn value(self: *Parser) Error!Value {
    if (self.done() or self.depth >= depth_max) return error.Unreadable;
    self.depth += 1;
    defer self.depth -= 1;
    if (self.take("<<")) return dictionary(self);
    return switch (self.bytes[self.pos]) {
        '/' => .{ .name = try name(self) },
        '(' => .{ .string = try literal(self) },
        '<' => .{ .string = try hex(self) },
        '[' => array(self),
        else => word(self),
    };
}

fn dictionary(self: *Parser) Error!Value {
    var entries: std.ArrayList(types.Entry) = .empty;
    while (!self.take(">>")) {
        const key = switch (try self.value()) {
            .name => |found| found,
            else => return error.Unreadable,
        };
        try entries.append(self.a, .{ .key = key, .value = try self.value() });
    }
    return .{ .dict = .{ .entries = entries.items } };
}

fn array(self: *Parser) Error!Value {
    self.pos += 1;
    var items: std.ArrayList(Value) = .empty;
    while (!self.take("]")) try items.append(self.a, try self.value());
    return .{ .array = items.items };
}

/// The characters up to a delimiter.
fn token(self: *Parser) []const u8 {
    const start = self.pos;
    while (self.pos < self.bytes.len and !characters.isDelimiter(self.bytes[self.pos])) self.pos += 1;
    return self.bytes[start..self.pos];
}

fn name(self: *Parser) Error![]const u8 {
    self.pos += 1;
    const found = token(self);
    var result: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < found.len) : (i += 1) {
        if (found[i] == '#' and i + 2 < found.len) {
            try result.append(self.a, std.fmt.parseInt(u8, found[i + 1 .. i + 3], 16) catch return error.Unreadable);
            i += 2;
        } else try result.append(self.a, found[i]);
    }
    return result.items;
}

fn hex(self: *Parser) Error![]const u8 {
    const end = std.mem.findScalarPos(u8, self.bytes, self.pos, '>') orelse return error.Unreadable;
    const digits = self.bytes[self.pos + 1 .. end];
    self.pos = end + 1;
    return characters.decodeHex(self.a, digits);
}

fn literal(self: *Parser) Error![]const u8 {
    var result: std.ArrayList(u8) = .empty;
    var open: usize = 0;
    self.pos += 1;
    while (self.pos < self.bytes.len) {
        const c = self.bytes[self.pos];
        self.pos += 1;
        if (c == '\\') {
            try escape(self, &result);
            continue;
        }
        if (c == ')') {
            if (open == 0) return result.items;
            open -= 1;
        }
        if (c == '(') open += 1;
        try result.append(self.a, c);
    }
    return error.Unreadable;
}

fn escape(self: *Parser, into: *std.ArrayList(u8)) Error!void {
    if (self.pos >= self.bytes.len) return error.Unreadable;
    const c = self.bytes[self.pos];
    self.pos += 1;
    // A backslash before the end of a line continues the string.
    if (c == '\r' or c == '\n') {
        if (c == '\r' and std.mem.startsWith(u8, self.bytes[self.pos..], "\n")) self.pos += 1;
        return;
    }
    if (c >= '0' and c <= '7') return into.append(self.a, octal(self, c));
    const from = "nrtbf";
    const to = "\n\r\t\x08\x0c";
    const at = std.mem.findScalar(u8, from, c);
    try into.append(self.a, if (at) |i| to[i] else c);
}

/// Up to three digits, the first already read.
fn octal(self: *Parser, first: u8) u8 {
    var result: u16 = first - '0';
    for (0..2) |_| {
        if (self.pos >= self.bytes.len or self.bytes[self.pos] < '0' or self.bytes[self.pos] > '7') break;
        result = result * 8 + (self.bytes[self.pos] - '0');
        self.pos += 1;
    }
    return @truncate(result);
}

/// A number, a reference, a keyword or an operator.
fn word(self: *Parser) Error!Value {
    const found = token(self);
    if (found.len == 0) return error.Unreadable;
    if (std.mem.eql(u8, found, "true")) return .{ .boolean = true };
    if (std.mem.eql(u8, found, "false")) return .{ .boolean = false };
    if (std.mem.eql(u8, found, "null")) return .null;
    const number = characters.numberOf(found) orelse return .{ .word = found };
    return reference(self, number) orelse .{ .number = number };
}

/// `n g R`, when `number` is followed by those.
fn reference(self: *Parser, number: f64) ?Value {
    const start = self.pos;
    self.skip();
    if (std.fmt.parseInt(u16, token(self), 10)) |generation| {
        if (closesReference(self, number)) return .{ .ref = .{ .number = @intFromFloat(number), .generation = generation } };
    } else |_| {}
    self.pos = start;
    return null;
}

fn closesReference(self: *Parser, number: f64) bool {
    if (!self.take("R") or number < 0 or number > std.math.maxInt(u32)) return false;
    return self.pos >= self.bytes.len or characters.isDelimiter(self.bytes[self.pos]);
}
