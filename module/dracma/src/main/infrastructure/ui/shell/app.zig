//! The app the platform runs: it keeps the UI, the book and the screens' state, feeds the UI with the platform's
//! events, describes the screen on each frame and hands the clipboard's requests to the platform.
//!
//! The interface of `shell/app/`, for the rest of `shell/` and for `shell.zig`, which gives it out.
const types = @import("infrastructure/ui/shell/app/types.zig");
pub const Application = types.Application;
