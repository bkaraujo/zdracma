//! The conversation with the Wayland compositor, with no socket: bytes in (`feed`), requests out (`outbox`), events for
//! the app (`pop`). It learns the globals, makes the window (surface, xdg-shell toplevel, decoration, scale), sizes it
//! by the monitor (`output.zig`), answers the compositor's pings, follows its size, state and scale, and moves, resizes,
//! maximizes or closes the window when the decoration it draws is clicked. The input is in `pointer.zig`, `keyboard.zig`
//! and `clipboard.zig`. What it never does is touch the system: the socket, the memory, the descriptors and the clock are the driver's (`System`).
//!
//! The interface of `platform/linux/session/`, for the rest of `platform/`.
const sessions = @import("infrastructure/ui/platform/linux/session/session.zig");
pub const seatVersion = sessions.seatVersion;
const types = @import("infrastructure/ui/platform/linux/session/types.zig");
pub const Error = types.Error;
pub const Options = types.Options;
pub const Session = types.Session;
pub const System = types.System;
