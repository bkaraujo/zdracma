//! CSS: reads the custom properties (`--name: value`) of a style sheet, so that the look a page takes from it also
//! serves code in Zig. `find` and `Declarations` read at run time or while compiling, without allocating; `properties`
//! fills a struct while compiling, and a property missing or that can't be read is a compile error.
//!
//! What is read: the rules of the top level, comments, quoted text, colors (`#RGB`, `#RRGGBB`, `#RRGGBBAA`) and whole
//! numbers of pixels (`12px`, `0`). Not read: `var()`, `calc()`, other units, and rules inside others (`@media`).
const std = @import("std");

/// Why a style sheet, or one of its values, can't be read.
pub const Error = error{
    /// A comment, a quoted text or a rule is not closed.
    Syntax,
    /// The value is not of the kind asked.
    InvalidValue,
};

/// A color, 8 bits a channel; `a` is 255 when opaque.
pub const Rgba = struct { r: u8, g: u8, b: u8, a: u8 = 255 };

/// One declaration of a rule: `name` with its dashes, `value` without the spaces around it.
pub const Declaration = struct { name: []const u8, value: []const u8 };

/// The body of the first rule of the top level whose selector is exactly `selector`; null when there is none.
pub fn rule(sheet: []const u8, selector: []const u8) Error!?[]const u8 {
    var at: usize = 0;
    while (true) {
        at = try skipBlank(sheet, at);
        const open = try find(sheet, at, "{;") orelse return null;
        // A statement without a body: `@import url(…);`.
        if (sheet[open] == ';') {
            at = open + 1;
            continue;
        }
        const close = try closing(sheet, open);
        if (std.mem.eql(u8, trimmed(sheet[at..open]), selector)) return sheet[open + 1 .. close];
        at = close + 1;
    }
}

/// The declarations of the body of a rule, in order.
pub const Declarations = struct {
    body: []const u8,
    at: usize = 0,

    pub fn next(self: *Declarations) Error!?Declaration {
        while (true) {
            self.at = try skipBlank(self.body, self.at);
            if (self.at == self.body.len) return null;
            const end = try find(self.body, self.at, ";") orelse self.body.len;
            const text = self.body[self.at..end];
            self.at = @min(end + 1, self.body.len);
            const colon = std.mem.indexOfScalar(u8, text, ':') orelse {
                if (trimmed(text).len == 0) continue;
                return error.Syntax;
            };
            return .{ .name = trimmed(text[0..colon]), .value = trimmed(text[colon + 1 ..]) };
        }
    }
};

/// The value of the property `name` in the body of a rule: the last one, as in CSS; null when there is none.
pub fn property(body: []const u8, name: []const u8) Error!?[]const u8 {
    var declarations: Declarations = .{ .body = body };
    var found: ?[]const u8 = null;
    while (try declarations.next()) |one| {
        if (std.mem.eql(u8, one.name, name)) found = one.value;
    }
    return found;
}

/// `#RGB`, `#RRGGBB` or `#RRGGBBAA`.
pub fn color(text: []const u8) Error!Rgba {
    if (text.len == 0 or text[0] != '#') return error.InvalidValue;
    const digits = text[1..];
    var channels: [4]u8 = .{ 0, 0, 0, 255 };
    switch (digits.len) {
        3 => for (digits, channels[0..3]) |digit, *channel| {
            channel.* = try hex(digit) * 17;
        },
        6, 8 => for (channels[0 .. digits.len / 2], 0..) |*channel, index| {
            channel.* = try hex(digits[2 * index]) * 16 + try hex(digits[2 * index + 1]);
        },
        else => return error.InvalidValue,
    }
    return .{ .r = channels[0], .g = channels[1], .b = channels[2], .a = channels[3] };
}

/// A whole number of pixels: `12px`, or `0`, which needs no unit.
pub fn pixels(comptime T: type, text: []const u8) Error!T {
    if (std.mem.eql(u8, text, "0")) return 0;
    if (!std.mem.endsWith(u8, text, "px")) return error.InvalidValue;
    return std.fmt.parseInt(T, text[0 .. text.len - 2], 10) catch error.InvalidValue;
}

/// `T` with each field filled by the property of its name in the rule `selector`: `prefix` and the name, `_` as `-`
/// (`on_primary` is `--on-primary`; with the prefix `space-`, `small` is `--space-small`). A struct with the fields
/// `r`, `g`, `b` and `a` is a color; an integer, pixels.
pub fn properties(comptime T: type, comptime sheet: []const u8, comptime selector: []const u8, comptime prefix: []const u8) T {
    comptime {
        @setEvalBranchQuota(4_000_000);
        const body = (rule(sheet, selector) catch |err| @compileError("css: " ++ @errorName(err) ++ " before the rule " ++ selector)) orelse
            @compileError("css: no rule " ++ selector);
        var result: T = undefined;
        for (std.meta.fieldNames(T)) |field| {
            const name = "--" ++ prefix ++ dashed(field);
            const text = (property(body, name) catch |err| @compileError("css: " ++ @errorName(err) ++ " in the rule " ++ selector)) orelse
                @compileError("css: no " ++ name ++ " in the rule " ++ selector);
            const Kind = @TypeOf(@field(result, field));
            const wrong = "css: " ++ name ++ " can't be " ++ text;
            if (@typeInfo(Kind) == .int) {
                @field(result, field) = pixels(Kind, text) catch @compileError(wrong);
            } else {
                const found = color(text) catch @compileError(wrong);
                @field(result, field) = .{ .r = found.r, .g = found.g, .b = found.b, .a = found.a };
            }
        }
        return result;
    }
}

fn dashed(comptime name: []const u8) []const u8 {
    var result: [name.len]u8 = name[0..name.len].*;
    std.mem.replaceScalar(u8, &result, '_', '-');
    const kept = result;
    return &kept;
}

fn hex(digit: u8) Error!u8 {
    return std.fmt.charToDigit(digit, 16) catch error.InvalidValue;
}

fn trimmed(text: []const u8) []const u8 {
    return std.mem.trim(u8, text, " \t\r\n");
}

/// The first place from `from` that is neither space nor comment.
fn skipBlank(text: []const u8, from: usize) Error!usize {
    var at = from;
    while (at < text.len) {
        if (std.ascii.isWhitespace(text[at])) {
            at += 1;
        } else if (std.mem.startsWith(u8, text[at..], "/*")) {
            at = try past(text, at);
        } else break;
    }
    return at;
}

/// Where the first of `wanted` is from `from`, outside comments and quoted text; null when there is none.
fn find(text: []const u8, from: usize, wanted: []const u8) Error!?usize {
    var at = from;
    while (at < text.len) {
        if (std.mem.indexOfScalar(u8, wanted, text[at]) != null) return at;
        at = try past(text, at);
    }
    return null;
}

/// The place after what is at `at`: a whole comment, a whole quoted text or one character.
fn past(text: []const u8, at: usize) Error!usize {
    if (std.mem.startsWith(u8, text[at..], "/*")) {
        const end = std.mem.indexOfPos(u8, text, at + 2, "*/") orelse return error.Syntax;
        return end + 2;
    }
    if (text[at] != '"' and text[at] != '\'') return at + 1;
    var end = at + 1;
    while (end < text.len) : (end += 1) {
        if (text[end] == '\\') end += 1 else if (text[end] == text[at]) return end + 1;
    }
    return error.Syntax;
}

/// The brace that closes the one at `open`.
fn closing(text: []const u8, open: usize) Error!usize {
    var depth: usize = 0;
    var at = open;
    while (try find(text, at, "{}")) |brace| {
        if (text[brace] == '{') depth += 1 else depth -= 1;
        if (depth == 0) return brace;
        at = brace + 1;
    }
    return error.Syntax;
}
