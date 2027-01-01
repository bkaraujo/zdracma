//! A keyboard layout compiled, as libxkbcommon keeps one: for each key code its groups, each a type (which modifiers
//! choose which level) and a keysym per level, and whether it repeats; the virtual modifiers, by the real ones they
//! stand for. Made from the compositor's text (`text.zig`) or the X server's tables (`core.zig`); `translate` is
//! `xkb_state_key_get_one_sym` and `_utf8`, with the modifiers and the group the system says.
//!
//! The interface of `platform/xkb/keymap/`, for the rest of `platform/`.
const bits = @import("infrastructure/ui/platform/xkb/keymap/bits.zig");
pub const bit = bits.bit;
const keymap = @import("infrastructure/ui/platform/xkb/keymap/keymap.zig");
pub const first_virtual = keymap.first_virtual;
pub const real_mask = keymap.real_mask;
const keymap_types = @import("infrastructure/ui/platform/xkb/keymap/types.zig");
pub const Entry = keymap_types.Entry;
pub const Group = keymap_types.Group;
pub const Key = keymap_types.Key;
pub const Keymap = keymap_types.Keymap;
pub const Real = keymap_types.Real;
pub const State = keymap_types.State;
pub const Translation = keymap_types.Translation;
pub const Type = keymap_types.Type;
