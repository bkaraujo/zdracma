//! The types of `platform/xkb/keymap`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const events = @import("infrastructure/ui/platform/event.zig");
const keymap = @import("infrastructure/ui/platform/xkb/keymap/keymap.zig");
const keysym = @import("infrastructure/ui/platform/xkb/keysym.zig");

/// The real modifiers, by their index in a mask: the virtual ones follow, from `first_virtual`.
pub const Real = enum(u5) { shift, lock, control, mod1, mod2, mod3, mod4, mod5 };

/// A mask of modifiers chooses a level; the ones of `preserve` stay for the caps (are not consumed).
pub const Entry = struct { mods: u32, level: u8, preserve: u32 = 0 };

/// How modifiers choose the level of a key; the first level when no entry has the ones in effect.
pub const Type = struct {
    name: []const u8,
    /// The modifiers the type looks at; the others do not change the level.
    mods: u32 = 0,
    entries: []const Entry = &.{},
};

/// A group of a key: its type, by index in `Keymap.types`, and its keysyms by level.
pub const Group = struct { type: u16 = 0, syms: []const u32 = &.{} };

/// A key of the layout; one with no groups types nothing.
pub const Key = struct {
    groups: []const Group = &.{},
    repeats: bool = false,
};

/// The state the system says: the modifiers in effect (pressed, latched and locked, real or virtual) and the group.
pub const State = struct { mods: u32 = 0, group: u32 = 0 };

/// What a key gives in a state: its keysym, what it types (in the caps and with Control), and the modifiers taken.
pub const Translation = struct { sym: u32 = keysym.no_symbol, text: events.Text = .{} };

/// The layout compiled; its slices are of the arena it was made in.
pub const Keymap = struct {
    /// By key code (the evdev code plus 8).
    keys: []const Key,
    /// Each type's masks already in real modifiers (`real`).
    types: []const Type,
    /// The real modifiers of each virtual one, by its index past `first_virtual`.
    virtual: []const u32 = &.{},

    pub const real = keymap.real;
    pub const translate = keymap.translate;
    pub const repeats = keymap.repeats;
    pub const modifiers = keymap.modifiers;
};
