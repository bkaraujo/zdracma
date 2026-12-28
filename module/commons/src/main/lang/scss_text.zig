//! The text of a SCSS sheet, for its parser and its expressions: comments out, brackets that match, parts between
//! separators. Quoted text is never looked into.
const std = @import("std");
const Allocator = std.mem.Allocator;

/// What can be wrong in a sheet. The place is in the `Position` the compiler keeps.
pub const Error = error{
    OutOfMemory,
    /// Not closed, or not where it can be.
    Syntax,
    /// Sass has it, this subset doesn't.
    Unsupported,
    /// A value of another kind was expected.
    WrongType,
    IncompatibleUnits,
    DivisionByZero,
    UnknownVariable,
    UnknownFunction,
    UnknownMixin,
    /// A namespace no `@use` made.
    UnknownModule,
    /// More, fewer or other arguments than the parameters.
    WrongArguments,
    OutOfRange,
    /// Rules or calls too deep one inside the other.
    TooDeep,
    /// More statements run than a sheet needs: a loop that doesn't end.
    TooLong,
    /// A file that uses itself.
    CircularUse,
    FileNotFound,
    ReadFailed,
    /// A declaration out of any rule.
    OutsideRule,
};

/// Where in the sheets.
pub const Position = struct { file: []const u8 = "", line: usize = 0 };

pub fn trimmed(text: []const u8) []const u8 {
    return std.mem.trim(u8, text, " \t\r\n");
}

/// Whether `char` goes in a name.
pub fn isName(char: u8) bool {
    return std.ascii.isAlphanumeric(char) or char == '-' or char == '_' or char == '\\' or char >= 0x80;
}

/// `source` with spaces in the place of its comments, `/* */` and `//` (but not the one of `http://`), the lines kept.
pub fn uncommented(a: Allocator, source: []const u8) Error![]u8 {
    const result = try a.dupe(u8, source);
    var at: usize = 0;
    while (at < source.len) {
        const rest = source[at..];
        if (isQuote(source[at])) {
            at = try pastQuoted(source, at);
        } else if (std.mem.startsWith(u8, rest, "/*")) {
            const end = (std.mem.indexOfPos(u8, source, at + 2, "*/") orelse return error.Syntax) + 2;
            blank(result[at..end]);
            at = end;
        } else if (std.mem.startsWith(u8, rest, "//") and (at == 0 or source[at - 1] != ':')) {
            const end = std.mem.indexOfScalarPos(u8, source, at, '\n') orelse source.len;
            blank(result[at..end]);
            at = end;
        } else at += 1;
    }
    return result;
}

fn blank(text: []u8) void {
    for (text) |*char| {
        if (char.* != '\n') char.* = ' ';
    }
}

pub fn isQuote(char: u8) bool {
    return char == '"' or char == '\'';
}

/// The place after the quoted text that opens at `at`.
pub fn pastQuoted(text: []const u8, at: usize) Error!usize {
    var end = at + 1;
    while (end < text.len) : (end += 1) {
        if (text[end] == '\\') end += 1 else if (text[end] == text[at]) return end + 1;
    }
    return error.Syntax;
}

/// The bracket that closes the one at `open`.
pub fn closing(text: []const u8, open: usize) Error!usize {
    return try find(text, open + 1, ")]}") orelse error.Syntax;
}

/// The first of `wanted` from `from` that is in no quoted text nor brackets; null when there is none.
pub fn find(text: []const u8, from: usize, wanted: []const u8) Error!?usize {
    var at = from;
    var depth: usize = 0;
    while (at < text.len) {
        const char = text[at];
        if (depth == 0 and std.mem.indexOfScalar(u8, wanted, char) != null) return at;
        if (isQuote(char)) {
            at = try pastQuoted(text, at);
            continue;
        }
        switch (char) {
            '(', '[', '{' => depth += 1,
            ')', ']', '}' => {
                if (depth == 0) return error.Syntax;
                depth -= 1;
            },
            else => {},
        }
        at += 1;
    }
    return if (depth == 0) null else error.Syntax;
}

/// The parts of `text` between commas, trimmed; the one after the last comma may be missing. None in a blank text.
pub fn split(a: Allocator, text: []const u8) Error![]const []const u8 {
    var parts: std.ArrayList([]const u8) = .empty;
    var from: usize = 0;
    while (try find(text, from, ",")) |comma| {
        try parts.append(a, trimmed(text[from..comma]));
        from = comma + 1;
    }
    const last = trimmed(text[from..]);
    if (last.len > 0) try parts.append(a, last);
    return parts.items;
}

/// The first word of `text` and what follows it, both trimmed.
pub fn word(text: []const u8) [2][]const u8 {
    var end: usize = 0;
    while (end < text.len and isName(text[end])) end += 1;
    return .{ text[0..end], trimmed(text[end..]) };
}
