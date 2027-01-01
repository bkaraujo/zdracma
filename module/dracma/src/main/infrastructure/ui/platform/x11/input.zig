//! The pointer and the keyboard of the X11 window. The server draws the frame and its borders (the window manager), so
//! all of the window is the app's: motion, buttons and the wheel (buttons 4 to 7) are events for it, in the window's
//! pixels. Keys go through the layout of the system (`platform/xkb`, from the server's tables of keysyms and of
//! modifiers), with the modifiers and the group of each event. The server repeats a held key as a release and a press
//! at the same time: those pairs are told apart and the press is a repetition. A repetition sooner than
//! `keyboard.min_delay` after the press, or with other modifiers than the press had, is not told (and none after it,
//! until the next press): a quick tap is one key.
//!
//! The interface of `platform/x11/input/`, for the rest of `platform/`.
const inputs = @import("infrastructure/ui/platform/x11/input/input.zig");
pub const flushRelease = inputs.flushRelease;
pub const keysyms = inputs.keysyms;
pub const modifierMapping = inputs.modifierMapping;
pub const modifiers = inputs.modifiers;
pub const on = inputs.on;
const types = @import("infrastructure/ui/platform/x11/input/types.zig");
pub const Input = types.Input;
pub const Layout = types.Layout;
