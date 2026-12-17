//! YAML scalars: the YAML 1.2 core schema for plain text, and the quoted forms, all on one line.

const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("serializer/processor.zig");
const Error = events.Error;
const Scalar = events.Scalar;

/// A plain scalar as the core schema reads it: null, boolean, integer (decimal, `0x`, `0o`), float, else text.
pub fn resolve(text: []const u8) Scalar {
    if (isOneOf(text, &.{ "", "~", "null", "Null", "NULL" })) return .null;
    if (isOneOf(text, &.{ "true", "True", "TRUE" })) return .{ .boolean = true };
    if (isOneOf(text, &.{ "false", "False", "FALSE" })) return .{ .boolean = false };
    if (isOneOf(text, &.{ ".inf", ".Inf", ".INF", "+.inf", "+.Inf", "+.INF" })) return .{ .float = std.math.inf(f64) };
    if (isOneOf(text, &.{ "-.inf", "-.Inf", "-.INF" })) return .{ .float = -std.math.inf(f64) };
    if (isOneOf(text, &.{ ".nan", ".NaN", ".NAN" })) return .{ .float = std.math.nan(f64) };
    if (integer(text)) |i| return .{ .int = i };
    if (isNumeric(text)) |f| return .{ .float = f };
    return .{ .string = text };
}

fn isOneOf(text: []const u8, words: []const []const u8) bool {
    for (words) |word| if (std.mem.eql(u8, text, word)) return true;
    return false;
}

fn integer(text: []const u8) ?i64 {
    if (std.mem.startsWith(u8, text, "0x")) return std.fmt.parseInt(i64, text[2..], 16) catch null;
    if (std.mem.startsWith(u8, text, "0o")) return std.fmt.parseInt(i64, text[2..], 8) catch null;
    for (text, 0..) |c, at| {
        if (!std.ascii.isDigit(c) and !(at == 0 and (c == '-' or c == '+'))) return null;
    }
    return std.fmt.parseInt(i64, text, 10) catch null;
}

fn isNumeric(text: []const u8) ?f64 {
    var digits = false;
    for (text) |c| {
        if (std.ascii.isDigit(c)) digits = true else if (std.mem.indexOfScalar(u8, "+-.eE", c) == null) return null;
    }
    if (!digits) return null;
    return std.fmt.parseFloat(f64, text) catch null;
}

/// A quoted scalar that starts at `text[0]` (a quote), decoded into `a`; `end` is set past the closing quote.
pub fn quoted(a: Allocator, text: []const u8, end: *usize) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var at: usize = 1;
    while (at < text.len) : (at += 1) {
        if (text[at] == text[0] and !doubled(text, at)) {
            end.* = at + 1;
            return out.toOwnedSlice(a);
        }
        if (doubled(text, at)) at += 1;
        if (text[at] == '\\' and text[0] == '"') at = try escape(a, text, at + 1, &out) else try out.append(a, text[at]);
    }
    return error.Syntax;
}

/// A quote written twice inside single quotes: one quote.
fn doubled(text: []const u8, at: usize) bool {
    return text[0] == '\'' and text[at] == '\'' and at + 1 < text.len and text[at + 1] == '\'';
}

/// The escape at `text[at]` (after the backslash); the index of its last character.
fn escape(a: Allocator, text: []const u8, at: usize, out: *std.ArrayList(u8)) Error!usize {
    if (at >= text.len) return error.Syntax;
    const plain: u8 = switch (text[at]) {
        '"', '\\', '/' => text[at],
        'n' => '\n',
        'r' => '\r',
        't' => '\t',
        'b' => 8,
        'f' => 12,
        'a' => 7,
        'e' => 27,
        '0' => 0,
        ' ' => ' ',
        'x' => return unicode(a, text, at, 2, out),
        'u' => return unicode(a, text, at, 4, out),
        else => return error.Syntax,
    };
    try out.append(a, plain);
    return at;
}

fn unicode(a: Allocator, text: []const u8, at: usize, digits: usize, out: *std.ArrayList(u8)) Error!usize {
    if (at + digits >= text.len) return error.Syntax;
    const code = std.fmt.parseInt(u21, text[at + 1 .. at + 1 + digits], 16) catch return error.Syntax;
    var buffer: [4]u8 = undefined;
    const size = std.unicode.utf8Encode(code, &buffer) catch return error.Syntax;
    try out.appendSlice(a, buffer[0..size]);
    return at + digits;
}

/// Whether text must be quoted to be read back as the same text: it is empty, starts with an indicator, holds `: ` or
/// ` #`, ends with `:` or a space, has a control character, or would resolve to another type.
pub fn needsQuotes(text: []const u8) bool {
    if (text.len == 0 or std.mem.indexOfScalar(u8, "-?:,[]{}#&*!|>'\"%@` ", text[0]) != null) return true;
    if (std.mem.indexOf(u8, text, ": ") != null or std.mem.indexOf(u8, text, " #") != null) return true;
    if (text[text.len - 1] == ':' or text[text.len - 1] == ' ') return true;
    return hasControl(text) or resolve(text) != .string;
}

fn hasControl(text: []const u8) bool {
    for (text) |c| if (c < 0x20 or c == 0x7f) return true;
    return false;
}
