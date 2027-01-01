//! The types of `platform/x11/input`.
const std = @import("std");

const keyboard = @import("infrastructure/ui/platform/linux/keyboard.zig");
const core = @import("infrastructure/ui/platform/xkb/core.zig");

/// The keyboard of the system: the `Keymap` of the Wayland window, made from the server's tables instead of the
/// compositor's keymap. `loadFn` of the keymap is not used.
pub const Layout = struct {
    keymap: keyboard.Keymap,
    /// Builds the layout of the server's tables; false when it cannot.
    mappingFn: *const fn (context: *anyopaque, mapping: core.Mapping) bool,
};

/// A key released, kept until the next message says whether it is half of a repetition.
const Released = struct { code: u8, time: u32, state: u16 };

/// The last key pressed (not repeated): when, with which modifiers, and whether its repetitions stopped.
pub const Pressed = struct { time: u32 = 0, state: u16 = 0, stopped: bool = false };

/// What the pointer and the keyboard keep from one event to the next, in the session.
pub const Input = struct {
    /// Buttons pressed and not released yet: the pointer is the app's while one is.
    held: u8 = 0,
    /// The pointer left while a button was held.
    outside: bool = false,
    focused: bool = false,
    /// The layout was made from the server's tables.
    loaded: bool = false,
    /// The keysyms of `GetKeyboardMapping`, kept until the reply of `GetModifierMapping` comes, and how many a key has.
    keysyms: std.ArrayList(u32) = .empty,
    per: u8 = 0,
    released: ?Released = null,
    pressed: Pressed = .{},
};
