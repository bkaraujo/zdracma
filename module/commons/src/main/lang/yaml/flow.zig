//! YAML flow collections and inline scalars on one line: `[a, b]`, `{a: 1}`, quoted and plain scalars.
const std = @import("std");

const scalars = @import("lang/yaml/scalar.zig");
const Flow = @import("lang/yaml/types.zig").Flow;
const serializer = @import("serializer.zig");

/// Plain scalars may not start with these: anchors, aliases, tags, directives, `?` keys, reserved indicators.
const reserved = "&*!%?@`";

/// The single-line value `text` (a quoted or plain scalar, or flow collections) as events.
pub fn inlineValue(a: std.mem.Allocator, text: []const u8, p: serializer.Processor) serializer.Error!void {
    var flow: Flow = .{ .a = a, .text = text };
    if (text.len > 0 and (text[0] == '[' or text[0] == '{' or text[0] == '"' or text[0] == '\'')) {
        try value(&flow, p);
        skipSpace(&flow);
        if (flow.at < text.len) return error.Syntax;
        return;
    }
    try p.scalar(try plain(text, false));
}

/// A plain scalar, resolved by the core schema; in a flow collection it ends at `,` `]` `}`.
fn plain(text: []const u8, in_flow: bool) serializer.Error!serializer.Scalar {
    if (text.len > 0 and std.mem.indexOfScalar(u8, reserved, text[0]) != null) return error.Syntax;
    if (text.len > 0 and (text[0] == '|' or text[0] == '>')) return error.Syntax;
    if (!in_flow and std.mem.indexOf(u8, text, ": ") != null) return error.Syntax;
    return scalars.resolve(text);
}

fn value(self: *Flow, p: serializer.Processor) serializer.Error!void {
    skipSpace(self);
    switch (peek(self)) {
        '[' => try list(self, p),
        '{' => try map(self, p),
        '"', '\'' => try p.scalar(.{ .string = try quote(self) }),
        else => try p.scalar(try plain(word(self, false), true)),
    }
}

fn list(self: *Flow, p: serializer.Processor) serializer.Error!void {
    try self.depth.enter();
    defer self.depth.leave();
    try p.startList();
    self.at += 1;
    if (!try closes(self, ']', true)) {
        while (true) {
            try value(self, p);
            if (try closes(self, ']', false)) break;
        }
    }
    try p.endList();
}

fn map(self: *Flow, p: serializer.Processor) serializer.Error!void {
    try self.depth.enter();
    defer self.depth.leave();
    try p.startMap();
    self.at += 1;
    if (!try closes(self, '}', true)) {
        while (true) {
            try p.key(try key(self));
            try value(self, p);
            if (try closes(self, '}', false)) break;
        }
    }
    try p.endMap();
}

fn key(self: *Flow) serializer.Error![]const u8 {
    skipSpace(self);
    const name = if (peek(self) == '"' or peek(self) == '\'') try quote(self) else try plainKey(self);
    skipSpace(self);
    if (peek(self) != ':') return error.Syntax;
    self.at += 1;
    return name;
}

fn plainKey(self: *Flow) serializer.Error![]const u8 {
    const name = word(self, true);
    if (name.len > 0 and std.mem.indexOfScalar(u8, reserved, name[0]) != null) return error.Syntax;
    return name;
}

/// Whether the container ends here (`first`: it may be empty; later: a comma continues it).
fn closes(self: *Flow, closing: u8, first: bool) serializer.Error!bool {
    skipSpace(self);
    const next = peek(self);
    if (next == closing) {
        self.at += 1;
        return true;
    }
    if (first) return false;
    if (next != ',') return error.Syntax;
    self.at += 1;
    return false;
}

fn quote(self: *Flow) serializer.Error![]const u8 {
    var end: usize = 0;
    const decoded = try scalars.quoted(self.a, self.text[self.at..], &end);
    self.at += end;
    return decoded;
}

/// A plain word: up to a flow indicator (`,` `]` `}`, and `:` in a key), trimmed.
fn word(self: *Flow, colon: bool) []const u8 {
    const start = self.at;
    while (self.at < self.text.len and !endsWord(self, colon)) self.at += 1;
    return std.mem.trim(u8, self.text[start..self.at], " ");
}

fn endsWord(self: *const Flow, colon: bool) bool {
    const c = self.text[self.at];
    return c == ']' or c == '}' or c == ',' or (colon and c == ':');
}

fn skipSpace(self: *Flow) void {
    while (peek(self) == ' ') self.at += 1;
}

fn peek(self: *const Flow) u8 {
    return if (self.at < self.text.len) self.text[self.at] else 0;
}
