//! The types of `platform/linux/keyboard`.
const events = @import("infrastructure/ui/platform/event.zig");

/// A key in the layout, with the modifiers in effect: its keysym, what it types, and whether it repeats when held.
pub const Translated = struct { sym: u32 = 0, text: events.Text = .{}, repeats: bool = false };

/// What turns key codes into keys: `xkb/layout.zig` in the program, a fake in the tests.
pub const Keymap = struct {
    context: *anyopaque,
    /// The keymap the compositor sent, `size` bytes of `fd`, which it takes (and closes). False when it cannot be read.
    loadFn: *const fn (context: *anyopaque, fd: i32, size: u32) bool,
    /// The modifiers as `wl_keyboard.modifiers` says them; the ones in effect.
    modifiersFn: *const fn (context: *anyopaque, mask: [4]u32) events.Modifiers,
    /// A key by its Linux input code, as `wl_keyboard.key` has it.
    keyFn: *const fn (context: *anyopaque, code: u32) Translated,
    /// A key pressed (not a repetition), through the dead keys and the Compose sequences, when the keymap has them.
    composeFn: ?*const fn (context: *anyopaque, translated: Translated) Translated = null,
};

/// The keyboard of the session: the layout, the modifiers in effect and the key that repeats.
pub const Keyboard = struct {
    /// Null where there is none (some tests): then the keys are not read.
    keymap: ?Keymap = null,
    /// The compositor's keymap was read.
    loaded: bool = false,
    modifiers: events.Modifiers = .{},
    /// Repetitions per second (0 is none) and the wait before the first, in milliseconds (never under `min_delay`).
    rate: u32 = 25,
    delay: u32 = 600,
    /// The key held that repeats, its code, and when it repeats next: null until the first `tick` after the press.
    repeating: ?Translated = null,
    code: u32 = 0,
    next: ?i64 = null,
    /// The time the driver last said.
    now: i64 = 0,
};
