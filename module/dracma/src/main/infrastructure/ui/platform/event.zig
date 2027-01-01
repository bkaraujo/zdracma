//! What the platform tells the app, in types of its own: no Wayland, no Win32 here, so the app and its tests do not
//! know which system the window is on. Positions are physical pixels of the window, origin at its top left corner.
//!
//! The interface of `platform/event/`, read as `platform.event`.
const types = @import("infrastructure/ui/platform/event/types.zig");
pub const Button = types.Button;
pub const Configure = types.Configure;
pub const Event = types.Event;
pub const Key = types.Key;
pub const KeyPress = types.KeyPress;
pub const Modifiers = types.Modifiers;
pub const MouseButton = types.MouseButton;
pub const Position = types.Position;
pub const Scroll = types.Scroll;
pub const Text = types.Text;
