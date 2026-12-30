//! Finds the rules of a style sheet and their declarations, past comments and quoted text.
const std = @import("std");

const types = @import("lang/css/types.zig");
const Error = types.Error;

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

pub fn next(self: *types.Declarations) Error!?types.Declaration {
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

/// The value of the property `name` in the body of a rule: the last one, as in CSS; null when there is none.
pub fn property(body: []const u8, name: []const u8) Error!?[]const u8 {
    var declarations: types.Declarations = .{ .body = body };
    var found: ?[]const u8 = null;
    while (try declarations.next()) |one| {
        if (std.mem.eql(u8, one.name, name)) found = one.value;
    }
    return found;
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
