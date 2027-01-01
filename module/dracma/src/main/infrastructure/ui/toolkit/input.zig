//! What the UI is told of the user, in its own types: the app turns the platform's events into these (the UI does not
//! know the platform). Positions are physical pixels of the window.
//!
//! The interface of `toolkit/input/`, read as `toolkit.input`.
const types = @import("infrastructure/ui/toolkit/input/types.zig");
pub const Event = types.Event;
pub const Frame = types.Frame;
pub const Key = types.Key;
pub const KeyPress = types.KeyPress;
pub const Modifiers = types.Modifiers;
pub const Queue = types.Queue;
