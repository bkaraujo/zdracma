//! The characters of the syntax, and the numbers written with them.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Error = @import("pdf/object/types.zig").Error;

pub fn isSpace(c: u8) bool {
    return std.mem.findScalar(u8, "\x00\t\n\x0c\r ", c) != null;
}

pub fn isDelimiter(c: u8) bool {
    return isSpace(c) or std.mem.findScalar(u8, "()<>[]{}/%", c) != null;
}

pub fn numberOf(text: []const u8) ?f64 {
    for (text) |c| {
        if (std.mem.findScalar(u8, "+-.0123456789", c) == null) return null;
    }
    return std.fmt.parseFloat(f64, text) catch null;
}

/// Pairs of hexadecimal digits, spaces aside; a digit left alone is followed by zero.
pub fn decodeHex(a: Allocator, digits: []const u8) Error![]const u8 {
    var result: std.ArrayList(u8) = .empty;
    var high: ?u8 = null;
    for (digits) |c| {
        if (isSpace(c)) continue;
        const found = std.fmt.charToDigit(c, 16) catch return error.Unreadable;
        if (high) |previous| {
            try result.append(a, previous * 16 + found);
            high = null;
        } else high = found;
    }
    if (high) |previous| try result.append(a, previous * 16);
    return result.items;
}
