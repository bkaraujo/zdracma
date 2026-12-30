//! YAML flow collections and inline scalars on one line: `[a, b]`, `{a: 1}`, quoted and plain scalars.

const std = @import("std");
const Allocator = std.mem.Allocator;

const scalars = @import("lang/yaml_scalar.zig");
const events = @import("serializer/processor.zig");
const Error = events.Error;
const Processor = events.Processor;

/// Plain scalars may not start with these: anchors, aliases, tags, directives, `?` keys, reserved indicators.
const reserved = "&*!%?@`";

/// The single-line value `text` (a quoted or plain scalar, or flow collections) as events.
pub fn inlineValue(a: Allocator, text: []const u8, p: Processor) Error!void {
    var flow: Flow = .{ .a = a, .text = text };
    if (text.len > 0 and (text[0] == '[' or text[0] == '{' or text[0] == '"' or text[0] == '\'')) {
        try flow.value(p);
        flow.skipSpace();
        if (flow.at < text.len) return error.Syntax;
        return;
    }
    try p.scalar(try plain(text, false));
}

/// A plain scalar, resolved by the core schema; in a flow collection it ends at `,` `]` `}`.
fn plain(text: []const u8, in_flow: bool) Error!events.Scalar {
    if (text.len > 0 and std.mem.indexOfScalar(u8, reserved, text[0]) != null) return error.Syntax;
    if (text.len > 0 and (text[0] == '|' or text[0] == '>')) return error.Syntax;
    if (!in_flow and std.mem.indexOf(u8, text, ": ") != null) return error.Syntax;
    return scalars.resolve(text);
}

/// Reads the value written in `text`, from `at` on, and sends it as events.
const Flow = struct {
    a: Allocator,
    text: []const u8,
    at: usize = 0,
    depth: events.Depth = .{},

    fn value(self: *Flow, p: Processor) Error!void {
        self.skipSpace();
        switch (self.peek()) {
            '[' => try self.list(p),
            '{' => try self.map(p),
            '"', '\'' => try p.scalar(.{ .string = try self.quote() }),
            else => try p.scalar(try plain(self.word(false), true)),
        }
    }

    fn list(self: *Flow, p: Processor) Error!void {
        try self.depth.enter();
        defer self.depth.leave();
        try p.startList();
        self.at += 1;
        if (!try self.closes(']', true)) {
            while (true) {
                try self.value(p);
                if (try self.closes(']', false)) break;
            }
        }
        try p.endList();
    }

    fn map(self: *Flow, p: Processor) Error!void {
        try self.depth.enter();
        defer self.depth.leave();
        try p.startMap();
        self.at += 1;
        if (!try self.closes('}', true)) {
            while (true) {
                try p.key(try self.key());
                try self.value(p);
                if (try self.closes('}', false)) break;
            }
        }
        try p.endMap();
    }

    fn key(self: *Flow) Error![]const u8 {
        self.skipSpace();
        const name = if (self.peek() == '"' or self.peek() == '\'') try self.quote() else try self.plainKey();
        self.skipSpace();
        if (self.peek() != ':') return error.Syntax;
        self.at += 1;
        return name;
    }

    fn plainKey(self: *Flow) Error![]const u8 {
        const name = self.word(true);
        if (name.len > 0 and std.mem.indexOfScalar(u8, reserved, name[0]) != null) return error.Syntax;
        return name;
    }

    /// Whether the container ends here (`first`: it may be empty; later: a comma continues it).
    fn closes(self: *Flow, closing: u8, first: bool) Error!bool {
        self.skipSpace();
        const next = self.peek();
        if (next == closing) {
            self.at += 1;
            return true;
        }
        if (first) return false;
        if (next != ',') return error.Syntax;
        self.at += 1;
        return false;
    }

    fn quote(self: *Flow) Error![]const u8 {
        var end: usize = 0;
        const decoded = try scalars.quoted(self.a, self.text[self.at..], &end);
        self.at += end;
        return decoded;
    }

    /// A plain word: up to a flow indicator (`,` `]` `}`, and `:` in a key), trimmed.
    fn word(self: *Flow, colon: bool) []const u8 {
        const start = self.at;
        while (self.at < self.text.len and !self.endsWord(colon)) self.at += 1;
        return std.mem.trim(u8, self.text[start..self.at], " ");
    }

    fn endsWord(self: *const Flow, colon: bool) bool {
        const c = self.text[self.at];
        return c == ']' or c == '}' or c == ',' or (colon and c == ':');
    }

    fn skipSpace(self: *Flow) void {
        while (self.peek() == ' ') self.at += 1;
    }

    fn peek(self: *const Flow) u8 {
        return if (self.at < self.text.len) self.text[self.at] else 0;
    }
};
