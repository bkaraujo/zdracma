//! A keyboard layout compiled, as libxkbcommon keeps one: for each key code its groups, each a type (which modifiers
//! choose which level) and a keysym per level, and whether it repeats; the virtual modifiers, by the real ones they
//! stand for. Made from the compositor's text (`text.zig`) or the X server's tables (`core.zig`); `translate` is
//! `xkb_state_key_get_one_sym` and `_utf8`, with the modifiers and the group the system says.
const std = @import("std");

const events = @import("infrastructure/ui/platform/event.zig");
const keysym = @import("infrastructure/ui/platform/xkb/keysym.zig");

/// The real modifiers, by their index in a mask: the virtual ones follow, from `first_virtual`.
pub const Real = enum(u5) { shift, lock, control, mod1, mod2, mod3, mod4, mod5 };
/// The index in a mask of the first virtual modifier, after the eight of `Real`.
pub const first_virtual = 8;
/// The bits of a mask that are real modifiers.
pub const real_mask: u32 = 0xff;

pub fn bit(real: Real) u32 {
    return @as(u32, 1) << @backingInt(real);
}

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

    /// `mods` in real modifiers: a virtual one stands for the real ones it maps to.
    pub fn real(self: *const Keymap, mods: u32) u32 {
        var result = mods & real_mask;
        for (self.virtual, 0..) |mapping, index| {
            if (mods & (@as(u32, 1) << @intCast(first_virtual + index)) != 0) result |= mapping;
        }
        return result;
    }

    /// The level of a key's group with `mods` (real), and the modifiers it takes (they make no caps).
    fn level(self: *const Keymap, group: Group, mods: u32) struct { u8, u32 } {
        if (group.type >= self.types.len) return .{ 0, 0 };
        const kind = self.types[group.type];
        const looked = mods & kind.mods;
        for (kind.entries) |entry| {
            if (entry.mods == looked) return .{ entry.level, kind.mods & ~entry.preserve };
        }
        return .{ 0, kind.mods };
    }

    /// The key of code `code` in `state`, with the caps of Lock and the control characters of Control when the
    /// key's type does not take them; nothing for a key the layout has not.
    pub fn translate(self: *const Keymap, code: u32, state: State) Translation {
        if (code >= self.keys.len) return .{};
        const key = self.keys[code];
        if (key.groups.len == 0) return .{};
        const group = key.groups[state.group % key.groups.len];
        const mods = self.real(state.mods);
        const found = self.level(group, mods);
        if (found[0] >= group.syms.len) return .{};
        var sym = group.syms[found[0]];
        const free = mods & ~found[1];
        if (free & bit(.lock) != 0) sym = keysym.upper(sym);
        var result: Translation = .{ .sym = sym, .text = keysym.text(sym) };
        if (free & bit(.control) != 0) control(&result.text);
        return result;
    }

    pub fn repeats(self: *const Keymap, code: u32) bool {
        if (code >= self.keys.len) return false;
        return self.keys[code].repeats;
    }

    /// The modifiers of the app in `mods`, whether real or virtual.
    pub fn modifiers(self: *const Keymap, mods: u32) events.Modifiers {
        const in = self.real(mods);
        return .{
            .shift = in & bit(.shift) != 0,
            .control = in & bit(.control) != 0,
            .alt = in & bit(.mod1) != 0,
            .super = in & bit(.mod4) != 0,
            .caps_lock = in & bit(.lock) != 0,
        };
    }
};

/// Control with an ASCII character: libxkbcommon's `XkbToControl` (`a` is 0x01, `2` is NUL, `8` is DEL).
fn control(text: *events.Text) void {
    if (text.len != 1) return;
    const c = text.bytes[0];
    text.bytes[0] = switch (c) {
        '@'...'~', ' ' => c & 0x1f,
        '2' => 0,
        '3'...'7' => c - ('3' - 0x1b),
        '8' => 0x7f,
        '/' => '_' & 0x1f,
        else => c,
    };
    // NUL types nothing.
    if (text.bytes[0] == 0) text.len = 0;
}
