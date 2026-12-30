//! Typed and imported text: lengths in code points, Unicode spaces.
const std = @import("std");
const Allocator = std.mem.Allocator;

const latin = @import("latin.zig");

/// `text` without the spaces of its ends: the ASCII ones, U+00A0, U+2000..U+200A, U+202F and U+3000.
pub fn strip(text: []const u8) []const u8 {
    var rest = text;
    while (spaceAtStart(rest)) |size| rest = rest[size..];
    while (spaceAtEnd(rest)) |size| rest = rest[0 .. rest.len - size];
    return rest;
}

pub fn isBlank(text: []const u8) bool {
    return strip(text).len == 0;
}

/// Code points; of text that is not UTF-8, bytes.
pub fn length(text: []const u8) usize {
    return std.unicode.utf8CountCodepoints(text) catch text.len;
}

/// The first `limit` code points at most; of text that is not UTF-8, bytes.
pub fn cut(text: []const u8, limit: usize) []const u8 {
    if (!std.unicode.utf8ValidateSlice(text)) return text[0..@min(text.len, limit)];
    var codes = std.unicode.Utf8View.initUnchecked(text).iterator();
    for (0..limit) |_| _ = codes.nextCodepointSlice() orelse return text;
    return text[0..codes.i];
}

/// Without accents, in capitals, with single spaces and none at the ends: what compares two names.
pub fn normalize(scratch: Allocator, source: []const u8) Allocator.Error![]const u8 {
    const text = strip(source);
    if (!std.unicode.utf8ValidateSlice(text)) return scratch.dupe(u8, text);
    var result: std.ArrayList(u8) = .empty;
    var codes = std.unicode.Utf8View.initUnchecked(text).iterator();
    var start: usize = 0;
    var spaced = false;
    while (codes.nextCodepoint()) |code| {
        const space = spaceAtStart(text[start..]) != null;
        start = codes.i;
        if (space) spaced = true;
        if (space or isMark(code)) continue;
        if (spaced) try result.append(scratch, ' ');
        spaced = false;
        try append(scratch, &result, capital(mapped(latin.folded, code)));
    }
    return result.items;
}

/// In capitals, keeping accents and spaces.
pub fn upper(scratch: Allocator, source: []const u8) Allocator.Error![]const u8 {
    if (!std.unicode.utf8ValidateSlice(source)) return scratch.dupe(u8, source);
    var result: std.ArrayList(u8) = .empty;
    var codes = std.unicode.Utf8View.initUnchecked(source).iterator();
    while (codes.nextCodepoint()) |code| try append(scratch, &result, capital(code));
    return result.items;
}

/// Each letter followed by a combining mark in the composed letter (NFC of Latin).
pub fn compose(scratch: Allocator, source: []const u8) Allocator.Error![]const u8 {
    if (!std.unicode.utf8ValidateSlice(source)) return scratch.dupe(u8, source);
    var result: std.ArrayList(u8) = .empty;
    var codes = std.unicode.Utf8View.initUnchecked(source).iterator();
    var held: ?u21 = null;
    while (codes.nextCodepoint()) |code| {
        if (held) |base| {
            if (composed(base, code)) |letter| {
                held = letter;
                continue;
            }
            try append(scratch, &result, base);
        }
        held = code;
    }
    if (held) |base| try append(scratch, &result, base);
    return result.items;
}

fn isMark(code: u21) bool {
    return code >= 0x300 and code <= 0x36F;
}

/// `code` comes from valid UTF-8 or from the tables, so it can always be written.
// unwraps: 1
fn append(scratch: Allocator, into: *std.ArrayList(u8), code: u21) Allocator.Error!void {
    var buffer: [4]u8 = undefined;
    const size = std.unicode.utf8Encode(code, &buffer) catch unreachable;
    try into.appendSlice(scratch, buffer[0..size]);
}

fn capital(code: u21) u21 {
    if (code < 128) return std.ascii.toUpper(@intCast(code));
    return mapped(latin.uppercase, code);
}

fn mapped(table: [latin.last - latin.first + 1]u16, code: u21) u21 {
    if (code < latin.first or code > latin.last) return code;
    return table[code - latin.first];
}

fn composed(base: u21, mark: u21) ?u21 {
    for (latin.compositions) |entry| {
        if (entry[0] == base and entry[1] == mark) return entry[2];
    }
    return null;
}

/// The spaces past ASCII that `strip` takes off, in UTF-8.
const wide_spaces = [_][]const u8{
    "\u{00A0}", "\u{2000}", "\u{2001}", "\u{2002}", "\u{2003}", "\u{2004}", "\u{2005}",
    "\u{2006}", "\u{2007}", "\u{2008}", "\u{2009}", "\u{200A}", "\u{202F}", "\u{3000}",
};

fn spaceAtStart(text: []const u8) ?usize {
    if (text.len == 0) return null;
    if (std.ascii.isWhitespace(text[0])) return 1;
    for (wide_spaces) |space| {
        if (std.mem.startsWith(u8, text, space)) return space.len;
    }
    return null;
}

fn spaceAtEnd(text: []const u8) ?usize {
    if (text.len == 0) return null;
    if (std.ascii.isWhitespace(text[text.len - 1])) return 1;
    for (wide_spaces) |space| {
        if (std.mem.endsWith(u8, text, space)) return space.len;
    }
    return null;
}
