//! The types of `platform/xkb/lexer`. The functions are in `lexer.zig`; a type names the ones that are its methods.
const lexer = @import("infrastructure/ui/platform/xkb/lexer/lexer.zig");

/// What a token is; `end` is given again and again once the text is over.
pub const Kind = enum { word, key, string, sign, end };

/// A piece of the text; its `text` is a slice of what the lexer reads.
pub const Token = struct {
    kind: Kind,
    /// The word, the key name without `<>`, the string without quotes, or the sign.
    text: []const u8 = "",

    pub const is = lexer.is;
    pub const isWord = lexer.isWord;
};

/// Gives the tokens of `text` one by one, with one of lookahead; allocates nothing.
pub const Lexer = struct {
    text: []const u8,
    at: usize = 0,
    /// The token `peek` read and `next` has not given yet.
    ahead: ?Token = null,

    pub const peek = lexer.peek;
    pub const next = lexer.next;
    pub const take = lexer.take;
};
