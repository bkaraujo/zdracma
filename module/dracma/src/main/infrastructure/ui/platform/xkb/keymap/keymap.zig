//! The methods of `Keymap`.
const events = @import("infrastructure/ui/platform/event.zig");
const bits = @import("infrastructure/ui/platform/xkb/keymap/bits.zig");
const keymap_types = @import("infrastructure/ui/platform/xkb/keymap/types.zig");
const Group = keymap_types.Group;
const Keymap = keymap_types.Keymap;
const State = keymap_types.State;
const Translation = keymap_types.Translation;

/// The index in a mask of the first virtual modifier, after the eight of `Real`.
pub const first_virtual = 8;
/// The bits of a mask that are real modifiers.
pub const real_mask: u32 = 0xff;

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
    const found = level(self, group, mods);
    if (found[0] >= group.syms.len) return .{};
    var sym = group.syms[found[0]];
    const free = mods & ~found[1];

    const keysym = @import("infrastructure/ui/platform/xkb/keysym.zig");
    if (free & bits.bit(.lock) != 0) sym = keysym.upper(sym);
    var result: Translation = .{ .sym = sym, .text = keysym.text(sym) };
    if (free & bits.bit(.control) != 0) bits.control(&result.text);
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
        .shift = in & bits.bit(.shift) != 0,
        .control = in & bits.bit(.control) != 0,
        .alt = in & bits.bit(.mod1) != 0,
        .super = in & bits.bit(.mod4) != 0,
        .caps_lock = in & bits.bit(.lock) != 0,
    };
}
