//! What `text.zig` reads of XKB's text and `compile.zig` turns into a `Keymap`: the definitions as written, by name.
const std = @import("std");

const keymaps = @import("infrastructure/ui/platform/xkb/keymap.zig");

/// The most groups (layouts) of a key; what the text has past them is read and dropped.
pub const max_groups = 4;

/// How an `interpret` matches the real modifiers bound to a key (`modifier_map`); in the order libxkbcommon tries
/// them, after the keysym.
pub const Match = enum { exactly, all_of, none_of, any_of, any_of_or_none };

/// An `interpret` of the compatibility: the keys it matches, and the virtual modifier and repetition it gives them.
pub const Interpret = struct {
    /// Null is `Any`.
    sym: ?u32,
    match: Match = .any_of_or_none,
    mods: u32 = keymaps.real_mask,
    /// The index of the virtual modifier it binds to the key, past the real ones.
    virtual: ?u5 = null,
    /// `useModMapMods= level1`: the modifiers bound count on the first level only.
    level_one: bool,
    repeat: bool,
};

/// A group of a key: its type's name when given, and its keysyms by level.
pub const Group = struct { type: ?[]const u8 = null, syms: ?[]const u32 = null };

/// A `key` of the symbols as written; a null field was not given.
pub const Key = struct {
    name: []const u8,
    groups: [max_groups]Group = @splat(.{}),
    /// The `type` with no group: for all of them.
    type: ?[]const u8 = null,
    repeat: ?bool = null,
    vmods: ?u32 = null,
};

/// A type as written: its masks may have virtual modifiers.
pub const Type = struct { name: []const u8, mods: u32 = 0, entries: std.ArrayList(keymaps.Entry) = .empty };

/// A key in a `modifier_map` of the real modifier `real`, by its name or by a keysym it has.
pub const Bound = struct { real: u5, key: ?[]const u8, sym: u32 };

/// The whole text read, what `compile.zig` takes; `codes` has the key code of each key name, aliases included.
pub const Parsed = struct {
    codes: std.StringHashMapUnmanaged(u32),
    /// The real modifiers of each virtual one when declared with them.
    vmods: []const u32,
    types: []const Type,
    interprets: []Interpret,
    keys: []const Key,
    bound: []const Bound,
};
