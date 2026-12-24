//! YAML, the subset configuration uses: block mappings and sequences (a sequence may sit at its key's indentation), flow
//! `[a, b]` / `{a: 1}` and quoted scalars on one line, `|` / `>` blocks with `-` / `+` chomping, comments and a leading
//! `---`. Scalars follow the core schema (`null`/`~`, booleans, decimal/`0x`/`0o` integers, floats, `.inf`, `.nan`); keys
//! are always text. Refused (`error.Syntax`, with the line in `position`): anchors, aliases, tags, directives, `?` keys,
//! multi-line plain or quoted scalars, a second document, tabs in the indentation, duplicate keys, more than
//! `processor.max_depth` blocks (or flow collections in one line) one inside the other.

const std = @import("std");
const Allocator = std.mem.Allocator;

const lines = @import("lang/yaml_lines.zig");
const printer = @import("lang/yaml_printer.zig");
pub const Printer = printer.Printer;
const pipeline = @import("serializer/pipeline.zig");
const events = @import("serializer/processor.zig");
const Error = events.Error;
const Processor = events.Processor;
const tree = @import("serializer/tree.zig");

/// YAML text as events. On `error.Syntax`, `position` is the line (counting from 1).
pub const Emitter = struct {
    source: []const u8,
    a: Allocator,
    position: usize = 1,
    rows: []lines.Line = &.{},
    at: usize = 0,
    depth: events.Depth = .{},

    pub fn emit(self: *Emitter, p: Processor) Error!void {
        self.rows = try lines.split(self.a, self.source, &self.position);
        self.at = 0;
        self.depth = .{};
        if (self.next()) |first| {
            if (std.mem.eql(u8, first.text, "---")) self.at += 1;
        }
        const first = self.next() orelse return;
        try self.node(p, first);
        if (self.next() != null) return self.fail();
    }

    fn fail(self: *Emitter) Error {
        self.position = @min(self.at + 1, self.rows.len);
        return error.Syntax;
    }

    /// The next line that says something, skipping blank and comment lines; `at` moves to it.
    fn next(self: *Emitter) ?*lines.Line {
        while (self.at < self.rows.len) : (self.at += 1) {
            if (self.rows[self.at].text.len > 0) return &self.rows[self.at];
        }
        return null;
    }

    /// The block that starts at `line`, the current one.
    fn node(self: *Emitter, p: Processor, line: *lines.Line) Error!void {
        if (lines.isEntry(line.text)) return self.sequence(p, line.indent);
        if (lines.colon(line.text) != null) return self.mapping(p, line.indent);
        self.at += 1;
        try self.inlineAt(p, line.text, self.at - 1);
    }

    /// An inline value found in row `row`: a syntax error is reported there.
    fn inlineAt(self: *Emitter, p: Processor, text: []const u8, row: usize) Error!void {
        self.position = row + 1;

        const flow = @import("lang/yaml_flow.zig");
        try flow.inlineValue(self.a, text, p);
    }

    fn failAt(self: *Emitter, row: usize) Error {
        self.at = row;
        return self.fail();
    }

    fn mapping(self: *Emitter, p: Processor, indent: usize) Error!void {
        self.depth.enter() catch return self.fail();
        defer self.depth.leave();
        try p.startMap();
        var seen: std.ArrayList([]const u8) = .empty;
        while (self.next()) |line| {
            if (line.indent < indent) break;
            if (line.indent > indent) return self.fail();
            const split = lines.colon(line.text) orelse return self.fail();
            const key = try self.keyName(line.text[0..split]);
            for (seen.items) |previous| if (std.mem.eql(u8, previous, key)) return self.fail();
            try seen.append(self.a, key);
            try p.key(key);
            self.at += 1;
            try self.value(p, indent, std.mem.trim(u8, line.text[split + 1 ..], " "), true);
        }
        try p.endMap();
    }

    fn keyName(self: *Emitter, raw: []const u8) Error![]const u8 {
        const text = std.mem.trimEnd(u8, raw, " ");
        if (text.len == 0 or text[0] != '"' and text[0] != '\'') {
            if (text.len > 0 and std.mem.indexOfScalar(u8, "&*!%?@`", text[0]) != null) return self.fail();
            return text;
        }
        var end: usize = 0;
        self.position = self.at + 1;

        const scalars = @import("lang/yaml_scalar.zig");
        const decoded = try scalars.quoted(self.a, text, &end);
        if (end != text.len) return self.fail();
        return decoded;
    }

    /// What follows `key:` or `-`: inline text, a block scalar, or a nested block on the next lines.
    fn value(self: *Emitter, p: Processor, parent: usize, rest: []const u8, in_map: bool) Error!void {
        if (rest.len > 0 and (rest[0] == '|' or rest[0] == '>')) return self.block(p, parent, rest);
        if (rest.len > 0) return self.inlineAt(p, rest, self.at - 1);
        const following = self.next() orelse return p.scalar(.null);
        if (following.indent > parent) return self.node(p, following);
        if (in_map and following.indent == parent and lines.isEntry(following.text)) return self.sequence(p, parent);
        try p.scalar(.null);
    }

    fn sequence(self: *Emitter, p: Processor, indent: usize) Error!void {
        self.depth.enter() catch return self.fail();
        defer self.depth.leave();
        try p.startList();
        while (self.next()) |line| {
            if (line.indent != indent or !lines.isEntry(line.text)) break;
            const rest = std.mem.trimStart(u8, line.text[1..], " ");
            if (rest.len == 0 or rest[0] == '|' or rest[0] == '>') {
                self.at += 1;
                try self.value(p, indent, rest, false);
                continue;
            }
            // The item is a block of its own that starts after the dash: look at it as a line at that column.
            line.indent = indent + (line.text.len - rest.len);
            line.text = rest;
            try self.node(p, line);
        }
        if (self.next()) |line| if (line.indent > indent) return self.fail();
        try p.endList();
    }

    /// A `|` (literal) or `>` (folded) block, with `-` (strip) or `+` (keep) chomping, after `header`.
    fn block(self: *Emitter, p: Processor, parent: usize, header: []const u8) Error!void {
        const folded = header[0] == '>';
        const mode = header[1..];
        if (mode.len > 1 or (mode.len == 1 and mode[0] != '-' and mode[0] != '+')) return self.failAt(self.at - 1);
        var body: std.ArrayList(u8) = .empty;
        const indent = self.blockIndent(parent);
        var blanks: usize = 0;
        while (self.at < self.rows.len) : (self.at += 1) {
            const row = self.rows[self.at];
            if (row.raw.len == row.indent) {
                blanks += 1;
                continue;
            }
            if (row.indent < indent) break;
            try self.append(&body, row.raw[indent..], blanks, folded);
            blanks = 0;
        }
        self.at -= @min(blanks, self.at);
        try self.chomp(&body, mode, blanks);
        try p.scalar(.{ .string = try body.toOwnedSlice(self.a) });
    }

    /// The indentation of a block scalar: that of its first line with text, which must be deeper than `parent`.
    fn blockIndent(self: *Emitter, parent: usize) usize {
        for (self.rows[self.at..]) |row| {
            if (row.raw.len > row.indent) return if (row.indent > parent) row.indent else std.math.maxInt(usize);
        }
        return std.math.maxInt(usize);
    }

    fn append(self: *Emitter, body: *std.ArrayList(u8), text: []const u8, blanks: usize, folded: bool) Error!void {
        if (body.items.len > 0) {
            const joined = if (folded and blanks == 0) " " else if (folded) "" else "\n";
            try body.appendSlice(self.a, joined);
            try body.appendNTimes(self.a, '\n', blanks);
        }
        try body.appendSlice(self.a, text);
    }

    fn chomp(self: *Emitter, body: *std.ArrayList(u8), mode: []const u8, blanks: usize) Error!void {
        if (mode.len == 1 and mode[0] == '-') return;
        if (body.items.len == 0) return;
        try body.append(self.a, '\n');
        if (mode.len == 1) try body.appendNTimes(self.a, '\n', blanks);
    }
};

/// The tree of a YAML text, built in `a` (an arena); null for an empty text.
pub fn parse(a: Allocator, text: []const u8) Error!?tree.Value {
    var emitter: Emitter = .{ .source = text, .a = a };
    return pipeline.build(a, &emitter, .replace);
}

/// Any value as YAML text, owned by the caller (`a` should be an arena).
pub fn write(a: Allocator, value: anytype) Error![]u8 {
    var out = Printer.init(a);
    try pipeline.emitValue(out.processor(), value);
    return out.text();
}
