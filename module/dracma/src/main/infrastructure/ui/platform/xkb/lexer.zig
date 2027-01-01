//! The words of XKB's text format: names (`Shift_L`, `interpret`, `1`, `0x1008ff12`), key names (`<AE01>`),
//! strings, and the signs between them. Comments (`//`, `#`, `/* */`) and spaces are skipped.
//!
//! The interface of `platform/xkb/lexer/`, for the rest of `platform/`.
const types = @import("infrastructure/ui/platform/xkb/lexer/types.zig");
pub const Kind = types.Kind;
pub const Lexer = types.Lexer;
pub const Token = types.Token;
