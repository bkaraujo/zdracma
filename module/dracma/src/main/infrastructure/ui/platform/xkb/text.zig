//! The keymap the Wayland compositor sends (`wl_keyboard.keymap`, format `xkb_v1`): XKB's text, as libxkbcommon
//! writes it, read into a `Keymap`. Read: the key codes and their aliases, the types (`map`, `preserve`), the virtual
//! modifiers, the `interpret`s of the compatibility (the virtual modifier and the repetition they give a key), and the
//! symbols (`[ ... ]` and `symbols[GroupN]`, `type`, `repeat`, `vmods`, `modifier_map`). The actions, the indicators
//! and the geometry are skipped: the compositor keeps the state and says the modifiers.
//! A key with no `type` gets the one libxkbcommon picks by its keysyms (`ONE_LEVEL` to `FOUR_LEVEL_KEYPAD`).
//!
//! The interface of `platform/xkb/text/`, for the rest of `platform/`.
const texts = @import("infrastructure/ui/platform/xkb/text/text.zig");
pub const parse = texts.parse;
const text_types = @import("infrastructure/ui/platform/xkb/text/types.zig");
pub const Error = text_types.Error;
