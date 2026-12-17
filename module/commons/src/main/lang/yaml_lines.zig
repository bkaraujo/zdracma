//! YAML source split into lines: indentation, and the content with comments and trailing space removed.

const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("serializer/processor.zig");
const Error = events.Error;

pub const Line = struct {
    /// The line as written, without its line break.
    raw: []const u8,
    indent: usize,
    /// What the line says: no indentation, no comment, no trailing space; empty for a blank or comment line.
    text: []const u8,
};

/// The lines of `source`; a tab in the indentation is a syntax error and `position` says the line.
pub fn split(a: Allocator, source: []const u8, position: *usize) Error![]Line {
    var lines: std.ArrayList(Line) = .empty;
    var parts = std.mem.splitScalar(u8, source, '\n');
    while (parts.next()) |part| {
        const raw = std.mem.trimEnd(u8, part, "\r");
        position.* = lines.items.len + 1;
        const indent = std.mem.indexOfNone(u8, raw, " ") orelse raw.len;
        if (indent < raw.len and raw[indent] == '\t') return error.Syntax;
        try lines.append(a, .{ .raw = raw, .indent = indent, .text = content(raw[indent..]) });
    }
    return lines.toOwnedSlice(a);
}

/// The text of a line without its comment (a `#` at the start or after a space, outside quotes) and trailing space.
pub fn content(text: []const u8) []const u8 {
    var quote: u8 = 0;
    for (text, 0..) |c, at| {
        if (quote == 0 and c == '#' and (at == 0 or text[at - 1] == ' ')) return std.mem.trimEnd(u8, text[0..at], " ");
        quote = nextQuote(text, at, quote);
    }
    return std.mem.trimEnd(u8, text, " ");
}

/// The quote that is open after `text[at]`: 0 for none.
fn nextQuote(text: []const u8, at: usize, quote: u8) u8 {
    const c = text[at];
    if (quote != 0) return if (c == quote) 0 else quote;
    return if ((c == '"' or c == '\'') and opensQuote(text, at)) c else 0;
}

/// A quote opens a quoted scalar at the start of a token, not inside a word (`it's`).
fn opensQuote(text: []const u8, at: usize) bool {
    return at == 0 or std.mem.indexOfScalar(u8, " [{,:", text[at - 1]) != null;
}

/// Whether `text` is a sequence entry (`- x` or a lone `-`).
pub fn isEntry(text: []const u8) bool {
    return std.mem.eql(u8, text, "-") or std.mem.startsWith(u8, text, "- ");
}

/// Where the key of a `key: value` line ends (the index of its colon), outside quotes; null if it is not a mapping line.
pub fn colon(text: []const u8) ?usize {
    if (text[0] == '[' or text[0] == '{') return null;
    var at: usize = 0;
    if (text[0] == '"' or text[0] == '\'') at = closing(text);
    while (at < text.len) : (at += 1) {
        if (text[at] == ':' and (at + 1 == text.len or text[at + 1] == ' ')) return at;
    }
    return null;
}

/// The index just past the closing quote of the quoted key at the start of `text` (0 if it does not close).
fn closing(text: []const u8) usize {
    const quote = text[0];
    var at: usize = 1;
    while (at < text.len) : (at += 1) {
        if (quote == '"' and text[at] == '\\') at += 1 else if (text[at] == quote) return at + 1;
    }
    return 0;
}
