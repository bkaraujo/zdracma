//! Draws the X11 window: the app's commands, with the CPU backend, only where they differ from the frame before, in
//! the session's memory, then copies those rectangles to the server. The window manager draws the frame.
//!
//! The interface of `platform/x11/window/`, for the rest of `platform/`.
const types = @import("infrastructure/ui/platform/x11/window/types.zig");
pub const Window = types.Window;
