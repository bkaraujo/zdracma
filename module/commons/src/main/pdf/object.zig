//! The objects of a PDF and their syntax (ISO 32000-1, 7.3).
const std = @import("std");
const Allocator = std.mem.Allocator;

/// `Unreadable`: the document is broken, asks for something not read here, or would spend more than its budget.
pub const Error = error{Unreadable} || Allocator.Error;

/// A reference to another object, `number generation R` in the file.
pub const Ref = struct { number: u32, generation: u16 = 0 };

/// A key of a dictionary, without its slash, and its value.
pub const Entry = struct { key: []const u8, value: Value };

/// The entries in the order of the file; a key it doesn't have is `.null`.
pub const Dict = struct {
    entries: []const Entry = &.{},

    pub fn get(self: Dict, key: []const u8) Value {
        for (self.entries) |entry| {
            if (std.mem.eql(u8, entry.key, key)) return entry.value;
        }
        return .null;
    }
};

/// `raw` is as in the file: maybe encrypted, maybe filtered.
pub const Stream = struct { dict: Dict, raw: []const u8 };

/// An object, or part of one. The `as…` functions give zero or nothing when it is of another kind, so that a document
/// missing something reads as one where it is empty.
pub const Value = union(enum) {
    null,
    boolean: bool,
    number: f64,
    name: []const u8,
    string: []const u8,
    array: []const Value,
    dict: Dict,
    stream: Stream,
    ref: Ref,
    /// A word that is none of these: an operator of a content stream.
    word: []const u8,

    pub fn asNumber(self: Value) f64 {
        return switch (self) {
            .number => |number| number,
            else => 0,
        };
    }

    /// A natural number that fits; zero otherwise.
    pub fn asIndex(self: Value) usize {
        const number = self.asNumber();
        return if (number >= 0 and number <= std.math.maxInt(u32)) @intFromFloat(number) else 0;
    }

    pub fn asName(self: Value) []const u8 {
        return switch (self) {
            .name => |name| name,
            else => "",
        };
    }

    pub fn asString(self: Value) []const u8 {
        return switch (self) {
            .string => |string| string,
            else => "",
        };
    }

    pub fn asArray(self: Value) []const Value {
        return switch (self) {
            .array => |array| array,
            else => &.{},
        };
    }

    /// That of a stream too.
    pub fn asDict(self: Value) Dict {
        return switch (self) {
            .dict => |dict| dict,
            .stream => |stream| stream.dict,
            else => .{},
        };
    }
};

pub fn isSpace(c: u8) bool {
    return std.mem.findScalar(u8, "\x00\t\n\x0c\r ", c) != null;
}

fn isDelimiter(c: u8) bool {
    return isSpace(c) or std.mem.findScalar(u8, "()<>[]{}/%", c) != null;
}

/// Deeper than this is not a document.
const depth_max = 64;

/// Reads values from `bytes`, from `pos` on: of the file, of a content stream or of the map of a font.
pub const Parser = struct {
    a: Allocator,
    bytes: []const u8,
    pos: usize = 0,
    depth: u8 = 0,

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
            } else if (isSpace(c)) {
                self.pos += 1;
            } else return;
        }
    }

    /// Takes `word` if it is next.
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
        if (self.take("<<")) return self.dictionary();
        return switch (self.bytes[self.pos]) {
            '/' => .{ .name = try self.name() },
            '(' => .{ .string = try self.literal() },
            '<' => .{ .string = try self.hex() },
            '[' => self.array(),
            else => self.word(),
        };
    }

    fn dictionary(self: *Parser) Error!Value {
        var entries: std.ArrayList(Entry) = .empty;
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
        while (self.pos < self.bytes.len and !isDelimiter(self.bytes[self.pos])) self.pos += 1;
        return self.bytes[start..self.pos];
    }

    fn name(self: *Parser) Error![]const u8 {
        self.pos += 1;
        const found = self.token();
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
        return decodeHex(self.a, digits);
    }

    fn literal(self: *Parser) Error![]const u8 {
        var result: std.ArrayList(u8) = .empty;
        var open: usize = 0;
        self.pos += 1;
        while (self.pos < self.bytes.len) {
            const c = self.bytes[self.pos];
            self.pos += 1;
            if (c == '\\') {
                try self.escape(&result);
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
        if (c >= '0' and c <= '7') return into.append(self.a, self.octal(c));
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
        const found = self.token();
        if (found.len == 0) return error.Unreadable;
        if (std.mem.eql(u8, found, "true")) return .{ .boolean = true };
        if (std.mem.eql(u8, found, "false")) return .{ .boolean = false };
        if (std.mem.eql(u8, found, "null")) return .null;
        const number = numberOf(found) orelse return .{ .word = found };
        return self.reference(number) orelse .{ .number = number };
    }

    /// `n g R`, when `number` is followed by those.
    fn reference(self: *Parser, number: f64) ?Value {
        const start = self.pos;
        self.skip();
        if (std.fmt.parseInt(u16, self.token(), 10)) |generation| {
            if (self.closesReference(number)) return .{ .ref = .{ .number = @intFromFloat(number), .generation = generation } };
        } else |_| {}
        self.pos = start;
        return null;
    }

    fn closesReference(self: *Parser, number: f64) bool {
        if (!self.take("R") or number < 0 or number > std.math.maxInt(u32)) return false;
        return self.pos >= self.bytes.len or isDelimiter(self.bytes[self.pos]);
    }
};

fn numberOf(text: []const u8) ?f64 {
    for (text) |c| {
        if (std.mem.findScalar(u8, "+-.0123456789", c) == null) return null;
    }
    return std.fmt.parseFloat(f64, text) catch null;
}

/// Pairs of hexadecimal digits, spaces aside; a digit left alone is followed by zero.
pub fn decodeHex(a: Allocator, digits: []const u8) Error![]const u8 {
    var result: std.ArrayList(u8) = .empty;
    var high: ?u8 = null;
    for (digits) |c| {
        if (isSpace(c)) continue;
        const found = std.fmt.charToDigit(c, 16) catch return error.Unreadable;
        if (high) |previous| {
            try result.append(a, previous * 16 + found);
            high = null;
        } else high = found;
    }
    if (high) |previous| try result.append(a, previous * 16);
    return result.items;
}
