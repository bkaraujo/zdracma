//! The Latin letters of a text: without accents, in capitals, composed with their marks.
const std = @import("std");
const Allocator = std.mem.Allocator;

const latin = @import("text/latin.zig");

/// Without accents, in capitals, with single spaces and none at the ends: what compares two names.
pub fn normalize(scratch: Allocator, source: []const u8) Allocator.Error![]const u8 {
    const spaces = @import("text/spaces.zig");
    const text = spaces.strip(source);
    if (!std.unicode.utf8ValidateSlice(text)) return scratch.dupe(u8, text);
    var result: std.ArrayList(u8) = .empty;
    var codes = std.unicode.Utf8View.initUnchecked(text).iterator();
    var start: usize = 0;
    var spaced = false;
    while (codes.nextCodepoint()) |code| {
        const space = spaces.atStart(text[start..]) != null;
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
