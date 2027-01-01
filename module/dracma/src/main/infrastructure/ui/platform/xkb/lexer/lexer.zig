//! The functions of `platform/xkb/lexer`; the types name the ones that are their methods.
const std = @import("std");

const types = @import("infrastructure/ui/platform/xkb/lexer/types.zig");
const Kind = types.Kind;
const Lexer = types.Lexer;
const Token = types.Token;

pub fn is(self: Token, sign: []const u8) bool {
    return self.kind == .sign and std.mem.eql(u8, self.text, sign);
}

pub fn isWord(self: Token, word: []const u8) bool {
    return self.kind == .word and std.ascii.eqlIgnoreCase(self.text, word);
}

pub fn peek(self: *Lexer) Token {
    if (self.ahead) |token| return token;
    const token = read(self);
    self.ahead = token;
    return token;
}

pub fn next(self: *Lexer) Token {
    const token = self.peek();
    self.ahead = null;
    return token;
}

/// The next token is `sign`, which is taken; false (and nothing taken) when it is another.
pub fn take(self: *Lexer, sign: []const u8) bool {
    if (!self.peek().is(sign)) return false;
    _ = self.next();
    return true;
}

fn read(self: *Lexer) Token {
    skip(self);
    if (self.at >= self.text.len) return .{ .kind = .end };
    const start = self.at;
    const c = self.text[start];
    if (c == '<') return until(self, .key, '>');
    if (c == '"') return until(self, .string, '"');
    if (isWordByte(c)) {
        while (self.at < self.text.len and isWordByte(self.text[self.at])) self.at += 1;
        return .{ .kind = .word, .text = self.text[start..self.at] };
    }
    self.at += 1;
    return .{ .kind = .sign, .text = self.text[start..self.at] };
}

/// A key name or a string, from after `text[at]` to `close`; to the end when it is not closed.
fn until(self: *Lexer, kind: Kind, close: u8) Token {
    const start = self.at + 1;
    const end = std.mem.indexOfScalarPos(u8, self.text, start, close) orelse self.text.len;
    self.at = @min(end + 1, self.text.len);
    return .{ .kind = kind, .text = self.text[start..end] };
}

/// Spaces and comments.
fn skip(self: *Lexer) void {
    while (self.at < self.text.len) {
        const rest = self.text[self.at..];
        if (std.ascii.isWhitespace(rest[0]) or rest[0] == 0) {
            self.at += 1;
        } else if (rest[0] == '#' or std.mem.startsWith(u8, rest, "//")) {
            self.at = std.mem.indexOfScalarPos(u8, self.text, self.at, '\n') orelse self.text.len;
        } else if (std.mem.startsWith(u8, rest, "/*")) {
            const end = std.mem.indexOfPos(u8, self.text, self.at + 2, "*/") orelse self.text.len - 2;
            self.at = end + 2;
        } else return;
    }
}

fn isWordByte(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_';
}
