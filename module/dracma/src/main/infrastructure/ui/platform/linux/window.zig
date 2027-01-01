//! Draws the window: the decoration of the session (when the client draws it) and the app's commands, with the CPU
//! backend, only where they differ from the frame before, in a buffer the compositor then shows.
//!
//! The interface of `platform/linux/window/`, for the rest of `platform/`.
const types = @import("infrastructure/ui/platform/linux/window/types.zig");
pub const Window = types.Window;
