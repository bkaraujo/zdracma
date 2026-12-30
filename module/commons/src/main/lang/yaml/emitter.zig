//! Reads YAML: the methods of `Emitter`, over the lines that `lines.zig` splits.
const std = @import("std");

const lines = @import("lang/yaml/lines.zig");
const types = @import("lang/yaml/types.zig");
const Emitter = types.Emitter;
const serializer = @import("serializer.zig");

pub fn emit(self: *Emitter, p: serializer.Processor) serializer.Error!void {
    self.rows = try lines.split(self.a, self.source, &self.position);
    self.at = 0;
    self.depth = .{};
    if (next(self)) |first| {
        if (std.mem.eql(u8, first.text, "---")) self.at += 1;
    }
    const first = next(self) orelse return;
    try node(self, p, first);
    if (next(self) != null) return fail(self);
}

fn fail(self: *Emitter) serializer.Error {
    self.position = @min(self.at + 1, self.rows.len);
    return error.Syntax;
}

/// The next line that says something, skipping blank and comment lines; `at` moves to it.
fn next(self: *Emitter) ?*types.Line {
    while (self.at < self.rows.len) : (self.at += 1) {
        if (self.rows[self.at].text.len > 0) return &self.rows[self.at];
    }
    return null;
}

/// The block that starts at `line`, the current one.
fn node(self: *Emitter, p: serializer.Processor, line: *types.Line) serializer.Error!void {
    if (lines.isEntry(line.text)) return sequence(self, p, line.indent);
    if (lines.colon(line.text) != null) return mapping(self, p, line.indent);
    self.at += 1;
    try inlineAt(self, p, line.text, self.at - 1);
}

/// An inline value found in row `row`: a syntax error is reported there.
fn inlineAt(self: *Emitter, p: serializer.Processor, text: []const u8, row: usize) serializer.Error!void {
    self.position = row + 1;

    const flow = @import("lang/yaml/flow.zig");
    try flow.inlineValue(self.a, text, p);
}

fn failAt(self: *Emitter, row: usize) serializer.Error {
    self.at = row;
    return fail(self);
}

fn mapping(self: *Emitter, p: serializer.Processor, indent: usize) serializer.Error!void {
    self.depth.enter() catch return fail(self);
    defer self.depth.leave();
    try p.startMap();
    var seen: std.ArrayList([]const u8) = .empty;
    while (next(self)) |line| {
        if (line.indent < indent) break;
        if (line.indent > indent) return fail(self);
        const split = lines.colon(line.text) orelse return fail(self);
        const key = try keyName(self, line.text[0..split]);
        for (seen.items) |previous| if (std.mem.eql(u8, previous, key)) return fail(self);
        try seen.append(self.a, key);
        try p.key(key);
        self.at += 1;
        try value(self, p, indent, std.mem.trim(u8, line.text[split + 1 ..], " "), true);
    }
    try p.endMap();
}

fn keyName(self: *Emitter, raw: []const u8) serializer.Error![]const u8 {
    const text = std.mem.trimEnd(u8, raw, " ");
    if (text.len == 0 or text[0] != '"' and text[0] != '\'') {
        if (text.len > 0 and std.mem.indexOfScalar(u8, "&*!%?@`", text[0]) != null) return fail(self);
        return text;
    }
    var end: usize = 0;
    self.position = self.at + 1;

    const scalars = @import("lang/yaml/scalar.zig");
    const decoded = try scalars.quoted(self.a, text, &end);
    if (end != text.len) return fail(self);
    return decoded;
}

/// What follows `key:` or `-`: inline text, a block scalar, or a nested block on the next lines.
fn value(self: *Emitter, p: serializer.Processor, parent: usize, rest: []const u8, in_map: bool) serializer.Error!void {
    if (rest.len > 0 and (rest[0] == '|' or rest[0] == '>')) return block(self, p, parent, rest);
    if (rest.len > 0) return inlineAt(self, p, rest, self.at - 1);
    const following = next(self) orelse return p.scalar(.null);
    if (following.indent > parent) return node(self, p, following);
    if (in_map and following.indent == parent and lines.isEntry(following.text)) return sequence(self, p, parent);
    try p.scalar(.null);
}

fn sequence(self: *Emitter, p: serializer.Processor, indent: usize) serializer.Error!void {
    self.depth.enter() catch return fail(self);
    defer self.depth.leave();
    try p.startList();
    while (next(self)) |line| {
        if (line.indent != indent or !lines.isEntry(line.text)) break;
        const rest = std.mem.trimStart(u8, line.text[1..], " ");
        if (rest.len == 0 or rest[0] == '|' or rest[0] == '>') {
            self.at += 1;
            try value(self, p, indent, rest, false);
            continue;
        }
        // The item is a block of its own that starts after the dash: look at it as a line at that column.
        line.indent = indent + (line.text.len - rest.len);
        line.text = rest;
        try node(self, p, line);
    }
    if (next(self)) |line| if (line.indent > indent) return fail(self);
    try p.endList();
}

/// A `|` (literal) or `>` (folded) block, with `-` (strip) or `+` (keep) chomping, after `header`.
fn block(self: *Emitter, p: serializer.Processor, parent: usize, header: []const u8) serializer.Error!void {
    const folded = header[0] == '>';
    const mode = header[1..];
    if (mode.len > 1 or (mode.len == 1 and mode[0] != '-' and mode[0] != '+')) return failAt(self, self.at - 1);
    var body: std.ArrayList(u8) = .empty;
    const indent = blockIndent(self, parent);
    var blanks: usize = 0;
    while (self.at < self.rows.len) : (self.at += 1) {
        const row = self.rows[self.at];
        if (row.raw.len == row.indent) {
            blanks += 1;
            continue;
        }
        if (row.indent < indent) break;
        try append(self, &body, row.raw[indent..], blanks, folded);
        blanks = 0;
    }
    self.at -= @min(blanks, self.at);
    try chomp(self, &body, mode, blanks);
    try p.scalar(.{ .string = try body.toOwnedSlice(self.a) });
}

/// The indentation of a block scalar: that of its first line with text, which must be deeper than `parent`.
fn blockIndent(self: *Emitter, parent: usize) usize {
    for (self.rows[self.at..]) |row| {
        if (row.raw.len > row.indent) return if (row.indent > parent) row.indent else std.math.maxInt(usize);
    }
    return std.math.maxInt(usize);
}

fn append(self: *Emitter, body: *std.ArrayList(u8), text: []const u8, blanks: usize, folded: bool) serializer.Error!void {
    if (body.items.len > 0) {
        const joined = if (folded and blanks == 0) " " else if (folded) "" else "\n";
        try body.appendSlice(self.a, joined);
        try body.appendNTimes(self.a, '\n', blanks);
    }
    try body.appendSlice(self.a, text);
}

fn chomp(self: *Emitter, body: *std.ArrayList(u8), mode: []const u8, blanks: usize) serializer.Error!void {
    if (mode.len == 1 and mode[0] == '-') return;
    if (body.items.len == 0) return;
    try body.append(self.a, '\n');
    if (mode.len == 1) try body.appendNTimes(self.a, '\n', blanks);
}
