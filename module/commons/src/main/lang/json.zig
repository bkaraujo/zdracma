//! JSON: text to document events and back. Numbers without a fraction or exponent are integers, others floats.

const std = @import("std");
const Allocator = std.mem.Allocator;

const pipeline = @import("serializer/pipeline.zig");
const printing = @import("serializer/printing.zig");
const events = @import("serializer/processor.zig");
const Error = events.Error;
const Processor = events.Processor;
const tree = @import("serializer/tree.zig");

/// JSON text as events, by recursive descent: one value and nothing but whitespace after it (an empty text is an empty
/// document). A key repeated in an object is sent again (the processor decides). On `error.Syntax`, `position` is where.
pub const Emitter = struct {
    source: []const u8,
    position: usize = 0,
    /// Holds the decoded text of strings with escapes; strings without escapes point into `source`.
    a: Allocator,
    depth: events.Depth = .{},

    pub fn emit(self: *Emitter, p: Processor) Error!void {
        self.position = 0;
        self.depth = .{};
        self.skipSpace();
        if (self.position >= self.source.len) return;
        try self.value(p);
        self.skipSpace();
        if (self.position < self.source.len) return error.Syntax;
    }

    fn value(self: *Emitter, p: Processor) Error!void {
        self.skipSpace();
        switch (self.peek()) {
            '{' => try self.object(p),
            '[' => try self.array(p),
            '"' => try p.scalar(.{ .string = try self.string() }),
            't' => try self.literal("true", p, .{ .boolean = true }),
            'f' => try self.literal("false", p, .{ .boolean = false }),
            'n' => try self.literal("null", p, .null),
            else => try p.scalar(try self.number()),
        }
    }

    fn object(self: *Emitter, p: Processor) Error!void {
        try self.depth.enter();
        defer self.depth.leave();
        try p.startMap();
        self.position += 1;
        if (try self.closes('}', true)) return p.endMap();
        while (true) {
            self.skipSpace();
            try p.key(try self.string());
            try self.expect(':');
            try self.value(p);
            if (try self.closes('}', false)) return p.endMap();
        }
    }

    fn array(self: *Emitter, p: Processor) Error!void {
        try self.depth.enter();
        defer self.depth.leave();
        try p.startList();
        self.position += 1;
        if (try self.closes(']', true)) return p.endList();
        while (true) {
            try self.value(p);
            if (try self.closes(']', false)) return p.endList();
        }
    }

    /// At the start of a container (`first`): whether it is empty. After a member: whether it ends or a comma follows.
    fn closes(self: *Emitter, closing: u8, first: bool) Error!bool {
        self.skipSpace();
        const next = self.peek();
        if (next == closing) {
            self.position += 1;
            return true;
        }
        if (first) return false;
        if (next != ',') return error.Syntax;
        self.position += 1;
        return false;
    }

    fn string(self: *Emitter) Error![]const u8 {
        try self.expect('"');
        const start = self.position;
        while (self.peek() != '"') {
            if (self.position >= self.source.len) return error.Syntax;
            if (self.peek() == '\\') return self.escaped(start);
            self.position += 1;
        }
        defer self.position += 1;
        return self.source[start..self.position];
    }

    /// The rest of a string that has escapes, decoded.
    fn escaped(self: *Emitter, start: usize) Error![]const u8 {
        var text: std.ArrayList(u8) = .empty;
        try text.appendSlice(self.a, self.source[start..self.position]);
        while (self.peek() != '"') {
            if (self.position >= self.source.len) return error.Syntax;
            const c = self.source[self.position];
            self.position += 1;
            if (c == '\\') try self.escape(&text) else try text.append(self.a, c);
        }
        self.position += 1;
        return text.toOwnedSlice(self.a);
    }

    fn escape(self: *Emitter, text: *std.ArrayList(u8)) Error!void {
        const code = self.peek();
        self.position += 1;
        const plain: u8 = switch (code) {
            '"', '\\', '/' => code,
            'n' => '\n',
            'r' => '\r',
            't' => '\t',
            'b' => 8,
            'f' => 12,
            'u' => return self.unicode(text),
            else => return error.Syntax,
        };
        try text.append(self.a, plain);
    }

    /// `\uXXXX`, with the low surrogate that must follow a high one.
    fn unicode(self: *Emitter, text: *std.ArrayList(u8)) Error!void {
        var code = try self.hex4();
        if (code >= 0xD800 and code < 0xDC00) code = try self.pair(code);
        var buffer: [4]u8 = undefined;
        const size = std.unicode.utf8Encode(code, &buffer) catch return error.Syntax;
        try text.appendSlice(self.a, buffer[0..size]);
    }

    fn pair(self: *Emitter, high: u21) Error!u21 {
        if (!std.mem.startsWith(u8, self.source[self.position..], "\\u")) return error.Syntax;
        self.position += 2;
        const low = try self.hex4();
        if (low < 0xDC00 or low > 0xDFFF) return error.Syntax;
        return 0x10000 + ((high - 0xD800) << 10) + (low - 0xDC00);
    }

    fn hex4(self: *Emitter) Error!u21 {
        if (self.position + 4 > self.source.len) return error.Syntax;
        const digits = self.source[self.position .. self.position + 4];
        self.position += 4;
        return std.fmt.parseInt(u21, digits, 16) catch error.Syntax;
    }

    fn literal(self: *Emitter, word: []const u8, p: Processor, scalar: events.Scalar) Error!void {
        if (!std.mem.startsWith(u8, self.source[self.position..], word)) return error.Syntax;
        self.position += word.len;
        try p.scalar(scalar);
    }

    fn number(self: *Emitter) Error!events.Scalar {
        const start = self.position;
        var fractional = false;
        while (std.mem.indexOfScalar(u8, "-+.eE0123456789", self.peek()) != null) : (self.position += 1) {
            fractional = fractional or std.mem.indexOfScalar(u8, ".eE", self.peek()) != null;
        }
        const text = self.source[start..self.position];
        if (!fractional) return .{ .int = std.fmt.parseInt(i64, text, 10) catch return error.Syntax };
        return .{ .float = std.fmt.parseFloat(f64, text) catch return error.Syntax };
    }

    fn expect(self: *Emitter, expected: u8) Error!void {
        self.skipSpace();
        if (self.peek() != expected) return error.Syntax;
        self.position += 1;
    }

    fn skipSpace(self: *Emitter) void {
        while (std.ascii.isWhitespace(self.peek())) self.position += 1;
    }

    /// The byte at the position, or 0 past the end (which no rule above accepts).
    fn peek(self: *const Emitter) u8 {
        return if (self.position < self.source.len) self.source[self.position] else 0;
    }
};

/// Document events as JSON text: compact, or pretty — indented by two, one member or item per line, `"key": value`,
/// empty ones as `{}` and `[]`.
pub const Printer = struct {
    out: printing.Output,
    pretty: bool,
    /// How many members or items each open container has received so far.
    counts: std.ArrayList(usize) = .empty,
    /// A key was just written: its value follows on the same line.
    after_key: bool = false,

    pub fn init(a: Allocator, pretty: bool) Printer {
        return .{ .out = .{ .a = a }, .pretty = pretty };
    }

    /// The text of the document; owned by the caller.
    pub fn text(self: *Printer) Allocator.Error![]u8 {
        return self.out.text.toOwnedSlice(self.out.a);
    }

    pub fn processor(self: *Printer) Processor {
        return .from(self);
    }

    pub fn startMap(self: *Printer) Error!void {
        try self.open('{');
    }

    pub fn key(self: *Printer, name: []const u8) Error!void {
        try self.next();
        try self.quote(name);
        try self.out.add(if (self.pretty) ": " else ":");
        self.after_key = true;
    }

    pub fn endMap(self: *Printer) Error!void {
        try self.close('}');
    }

    pub fn startList(self: *Printer) Error!void {
        try self.open('[');
    }

    pub fn endList(self: *Printer) Error!void {
        try self.close(']');
    }

    pub fn scalar(self: *Printer, value: events.Scalar) Error!void {
        try self.position();
        switch (value) {
            .null => try self.out.add("null"),
            .boolean => |b| try self.out.add(if (b) "true" else "false"),
            .int => |i| try self.out.print("{d}", .{i}),
            .float => |f| try self.float(f),
            .string => |s| try self.quote(s),
        }
    }

    /// JSON has no `inf` or `nan`: they become null.
    fn float(self: *Printer, f: f64) Error!void {
        if (std.math.isFinite(f)) try self.out.print("{d}", .{f}) else try self.out.add("null");
    }

    fn open(self: *Printer, bracket: u8) Error!void {
        try self.position();
        try self.out.text.append(self.out.a, bracket);
        try self.counts.append(self.out.a, 0);
    }

    fn close(self: *Printer, bracket: u8) Error!void {
        const count = self.counts.pop() orelse return error.OutOfOrder;
        if (count > 0) try self.newLine();
        try self.out.text.append(self.out.a, bracket);
    }

    /// Where a value goes: after its key, or as the next item of a list.
    fn position(self: *Printer) Error!void {
        if (self.after_key) self.after_key = false else if (self.counts.items.len > 0) try self.next();
    }

    /// The separator and line before the next member or item of the open container.
    fn next(self: *Printer) Error!void {
        if (self.counts.items.len == 0) return error.OutOfOrder;
        const count = &self.counts.items[self.counts.items.len - 1];
        if (count.* > 0) try self.out.add(",");
        count.* += 1;
        try self.newLine();
    }

    fn newLine(self: *Printer) Error!void {
        if (self.pretty) try self.out.line(self.counts.items.len, "  ");
    }

    fn quote(self: *Printer, value: []const u8) Error!void {
        try self.out.add("\"");
        for (value) |c| switch (c) {
            '"' => try self.out.add("\\\""),
            '\\' => try self.out.add("\\\\"),
            '\n' => try self.out.add("\\n"),
            '\r' => try self.out.add("\\r"),
            '\t' => try self.out.add("\\t"),
            0...8, 11, 12, 14...31 => try self.out.print("\\u{x:0>4}", .{c}),
            else => try self.out.text.append(self.out.a, c),
        };
        try self.out.add("\"");
    }
};

/// The tree of a JSON text, built in `a` (an arena); null for an empty text. `error.Syntax` for invalid JSON.
pub fn parse(a: Allocator, text: []const u8) Error!?tree.Value {
    var emitter: Emitter = .{ .source = text, .a = a };
    return pipeline.build(a, &emitter, .replace);
}

/// Any value (`pipeline.emitValue`) as JSON text, owned by the caller.
pub fn write(a: Allocator, value: anytype, pretty: bool) Error![]u8 {
    var printer = Printer.init(a, pretty);
    try pipeline.emitValue(printer.processor(), value);
    return printer.text();
}
