//! YAML source split into lines: indentation, and the content with comments and trailing space removed.

const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("serializer/processor.zig");
const Error = events.Error;

/// A line of the source, of which it is a slice; `indent` is how many spaces it begins with.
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
    var at: usize = 0;
    while (at < text.len) {
        if (quote != 0) {
            const size = inside(text, at, quote);
            if (size == 0) quote = 0;
            at += @max(size, 1);
            continue;
        }
        const c = text[at];
        if (c == '#' and (at == 0 or text[at - 1] == ' ')) return std.mem.trimEnd(u8, text[0..at], " ");
        if ((c == '"' or c == '\'') and opensQuote(text, at)) quote = c;
        at += 1;
    }
    return std.mem.trimEnd(u8, text, " ");
}

/// The bytes of what is at `text[at]`, within `quote`: 2 for an escape (`\"` in double quotes, `''` in single ones), 0
/// for the quote that closes it.
fn inside(text: []const u8, at: usize, quote: u8) usize {
    if (quote == '"' and text[at] == '\\') return 2;
    if (text[at] != quote) return 1;
    return if (quote == '\'' and at + 1 < text.len and text[at + 1] == quote) 2 else 0;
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
    var at: usize = 1;
    while (at < text.len) {
        const size = inside(text, at, text[0]);
        if (size == 0) return at + 1;
        at += size;
    }
    return 0;
}
