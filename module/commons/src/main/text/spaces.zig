//! The spaces of a text, those of Unicode included.
const std = @import("std");

/// The spaces past ASCII that `strip` takes off, in UTF-8.
const wide_spaces = [_][]const u8{
    "\u{00A0}", "\u{2000}", "\u{2001}", "\u{2002}", "\u{2003}", "\u{2004}", "\u{2005}",
    "\u{2006}", "\u{2007}", "\u{2008}", "\u{2009}", "\u{200A}", "\u{202F}", "\u{3000}",
};

/// `text` without the spaces of its ends: the ASCII ones, U+00A0, U+2000..U+200A, U+202F and U+3000.
pub fn strip(text: []const u8) []const u8 {
    var rest = text;
    while (atStart(rest)) |size| rest = rest[size..];
    while (atEnd(rest)) |size| rest = rest[0 .. rest.len - size];
    return rest;
}

pub fn isBlank(text: []const u8) bool {
    return strip(text).len == 0;
}

/// The bytes of the space `text` starts with; null when it starts with none.
pub fn atStart(text: []const u8) ?usize {
    if (text.len == 0) return null;
    if (std.ascii.isWhitespace(text[0])) return 1;
    for (wide_spaces) |space| {
        if (std.mem.startsWith(u8, text, space)) return space.len;
    }
    return null;
}

fn atEnd(text: []const u8) ?usize {
    if (text.len == 0) return null;
    if (std.ascii.isWhitespace(text[text.len - 1])) return 1;
    for (wide_spaces) |space| {
        if (std.mem.endsWith(u8, text, space)) return space.len;
    }
    return null;
}
