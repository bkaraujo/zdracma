//! SCSS text as a tree of statements (Composite): a rule or an at-rule holds the statements of its block. What each
//! says (selectors, values, conditions) stays as text: `scss_evaluator.zig` reads it when it runs.
const std = @import("std");
const Allocator = std.mem.Allocator;

const texts = @import("lang/scss_text.zig");
const Error = texts.Error;

/// Rules one inside the other: the reading is recursive.
const max_depth = 64;

/// A statement, with the line it begins on, from 1. Its texts are slices of the source without comments.
pub const Node = struct {
    line: usize,
    kind: union(enum) {
        /// `name: value;`
        declaration: struct { name: []const u8, value: []const u8 },
        /// `$name: value !default !global;`
        variable: struct { name: []const u8, value: []const u8, default: bool, global: bool },
        /// `selector { … }`
        rule: struct { selector: []const u8, body: []const Node },
        /// `@name prelude;` or, with a body, `@name prelude { … }`
        at: struct { name: []const u8, prelude: []const u8, body: ?[]const Node },
    },
};

/// The statements of `source`; on an error, `line` is where.
pub fn parse(a: Allocator, source: []const u8, line: *usize) Error![]const Node {
    line.* = 1;
    var parser: Parser = .{ .a = a, .text = try texts.uncommented(a, source), .line = line };
    const nodes = try parser.block();
    return if (parser.at < parser.text.len) error.Syntax else nodes;
}

/// Reads the statements from `at` on. `line` is the one of the caller, moved along so that on an error it says where.
const Parser = struct {
    a: Allocator,
    text: []const u8,
    line: *usize,
    at: usize = 0,
    depth: usize = 0,

    /// Statements up to the brace that closes them, or the end.
    fn block(self: *Parser) Error![]const Node {
        var nodes: std.ArrayList(Node) = .empty;
        while (true) {
            self.skip();
            if (self.at == self.text.len or self.text[self.at] == '}') return nodes.items;
            try nodes.append(self.a, try self.statement());
        }
    }

    /// Past spaces and stray semicolons, counting lines.
    fn skip(self: *Parser) void {
        while (self.at < self.text.len) : (self.at += 1) {
            const char = self.text[self.at];
            if (!std.ascii.isWhitespace(char) and char != ';') return;
            if (char == '\n') self.line.* += 1;
        }
    }

    fn statement(self: *Parser) Error!Node {
        const line = self.line.*;
        const end = try self.ending();
        const text = texts.trimmed(self.text[self.at..end]);
        self.line.* += std.mem.countScalar(u8, self.text[self.at..end], '\n');
        self.at = end;
        const body = if (end < self.text.len and self.text[end] == '{') try self.braces() else null;
        if (text.len == 0) return error.Syntax;
        if (text[0] == '@') {
            const name, const prelude = texts.word(text[1..]);
            return .{ .line = line, .kind = .{ .at = .{ .name = name, .prelude = prelude, .body = body } } };
        }
        if (body) |nodes| {
            // `font: { family: … }`.
            if (text[text.len - 1] == ':') return error.Unsupported;
            return .{ .line = line, .kind = .{ .rule = .{ .selector = text, .body = nodes } } };
        }
        const colon = try texts.find(text, 0, ":") orelse {
            self.line.* = line;
            return error.Syntax;
        };
        const name = texts.trimmed(text[0..colon]);
        const value = texts.trimmed(text[colon + 1 ..]);
        if (name.len > 0 and name[0] == '$') return .{ .line = line, .kind = .{ .variable = flagged(name[1..], value) } };
        return .{ .line = line, .kind = .{ .declaration = .{ .name = name, .value = value } } };
    }

    /// Where the statement at `at` ends: its semicolon, the brace that opens its body or the one that closes its parent.
    fn ending(self: *Parser) Error!usize {
        var from = self.at;
        // The value of a custom property may have braces.
        const wanted = if (std.mem.startsWith(u8, self.text[from..], "--")) ";}" else ";{}";
        while (try texts.find(self.text, from, wanted)) |end| {
            // `#{…}` is part of the text.
            if (self.text[end] != '{' or end == self.at or self.text[end - 1] != '#') return end;
            from = try texts.closing(self.text, end) + 1;
        }
        return self.text.len;
    }

    /// The statements between the braces that open at `at`.
    fn braces(self: *Parser) Error![]const Node {
        if (self.depth == max_depth) return error.TooDeep;
        self.depth += 1;
        defer self.depth -= 1;
        self.at += 1;
        const nodes = try self.block();
        if (self.at == self.text.len) return error.Syntax;
        self.at += 1;
        return nodes;
    }
};

/// `$name` with the flags at the end of its value read.
fn flagged(name: []const u8, given: []const u8) @FieldType(@FieldType(Node, "kind"), "variable") {
    var value = given;
    var default = false;
    var global = false;
    while (true) {
        if (std.mem.cutSuffix(u8, value, "!default")) |rest| {
            default = true;
            value = texts.trimmed(rest);
        } else if (std.mem.cutSuffix(u8, value, "!global")) |rest| {
            global = true;
            value = texts.trimmed(rest);
        } else break;
    }
    return .{ .name = name, .value = value, .default = default, .global = global };
}
