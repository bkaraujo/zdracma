//! The types of `platform/xkb/text`.
// file_length: 700
const std = @import("std");
const Allocator = std.mem.Allocator;

const definitions = @import("infrastructure/ui/platform/xkb/definitions.zig");
const Interpret = definitions.Interpret;
const KeyDef = definitions.Key;
const TypeDef = definitions.Type;
const lexers = @import("infrastructure/ui/platform/xkb/lexer.zig");
const Lexer = lexers.Lexer;

/// `Syntax`: the text is not XKB's, or goes past a limit of this reader.
pub const Error = error{Syntax} || Allocator.Error;

/// The sections of a keymap; `other` is one not read, whose statements are skipped.
pub const Section = enum { keycodes, types, compat, symbols, other };

// fields: 12
pub const Parser = struct {
    arena: Allocator,
    lexer: Lexer,
    codes: std.StringHashMapUnmanaged(u32) = .empty,
    aliases: std.ArrayList([2][]const u8) = .empty,
    vmods: std.ArrayList([]const u8) = .empty,
    /// The real modifiers a virtual one was declared with (`NumLock= Mod2`), by its index.
    declared: std.ArrayList(u32) = .empty,
    types: std.ArrayList(TypeDef) = .empty,
    interprets: std.ArrayList(Interpret) = .empty,
    level_one: bool = false,
    repeat: bool = false,
    keys: std.ArrayList(KeyDef) = .empty,
    bound: std.ArrayList(definitions.Bound) = .empty,
};
