//! The words of XKB's text format: names (`Shift_L`, `interpret`, `1`, `0x1008ff12`), key names (`<AE01>`),
//! strings, and the signs between them. Comments (`//`, `#`, `/* */`) and spaces are skipped.
const std = @import("std");

/// What a token is; `end` is given again and again once the text is over.
pub const Kind = enum { word, key, string, sign, end };

/// A piece of the text; its `text` is a slice of what the lexer reads.
pub const Token = struct {
    kind: Kind,
    /// The word, the key name without `<>`, the string without quotes, or the sign.
    text: []const u8 = "",

    pub fn is(self: Token, sign: []const u8) bool {
        return self.kind == .sign and std.mem.eql(u8, self.text, sign);
    }

    pub fn isWord(self: Token, word: []const u8) bool {
        return self.kind == .word and std.ascii.eqlIgnoreCase(self.text, word);
    }
};

/// Gives the tokens of `text` one by one, with one of lookahead; allocates nothing.
pub const Lexer = struct {
    text: []const u8,
    at: usize = 0,
    /// The token `peek` read and `next` has not given yet.
    ahead: ?Token = null,

    pub fn peek(self: *Lexer) Token {
        if (self.ahead) |token| return token;
        const token = self.read();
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
        self.skip();
        if (self.at >= self.text.len) return .{ .kind = .end };
        const start = self.at;
        const c = self.text[start];
        if (c == '<') return self.until(.key, '>');
        if (c == '"') return self.until(.string, '"');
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
};

fn isWordByte(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_';
}
