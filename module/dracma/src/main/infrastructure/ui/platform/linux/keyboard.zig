//! The `wl_keyboard` of the session: keys as the system's layout makes them (`platform/xkb`, behind `Keymap`), the
//! modifiers held, the focus of the window, and the repetition of a held key. There is no clock here: the driver
//! says the time (`tick`, in milliseconds of a clock of its own) and asks when the next repetition is due (`deadline`).
//! The wait before the first repetition counts from the first `tick` after the press, never from an older time: the
//! loop may have slept for minutes before the press came, and a wait counted from then is already over.
//!
//! The interface of `platform/linux/keyboard/`, for the rest of `platform/`.
const keyboards = @import("infrastructure/ui/platform/linux/keyboard/keyboard.zig");
pub const deadline = keyboards.deadline;
pub const gone = keyboards.gone;
pub const min_delay = keyboards.min_delay;
pub const on = keyboards.on;
pub const tick = keyboards.tick;
pub const typed = keyboards.typed;
const types = @import("infrastructure/ui/platform/linux/keyboard/types.zig");
pub const Keyboard = types.Keyboard;
pub const Keymap = types.Keymap;
pub const Translated = types.Translated;
