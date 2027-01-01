//! The conversation with the X server, with no socket: bytes in (`feed`), requests out (`out`), events for the app
//! (`pop`). It sends the setup, asks for the atoms, MIT-SHM, the desktop's scale and the monitors (RandR), then makes
//! the window in the middle of a monitor (its size and place, its name, its class, the arrow of the pointer, closing by
//! the window manager) and follows its size; the window manager draws the frame. Replies are matched to their requests
//! by sequence number. Input is in `input.zig`, the clipboard in `clipboard.zig`, the memory drawn in and its way to
//! the server in `image.zig`, the monitors in `randr.zig`. What it never does is touch the
//! system: the socket, the memory and the descriptors are the driver's (`System`).
//!
//! The interface of `platform/x11/session/`, for the rest of `platform/`.
const session = @import("infrastructure/ui/platform/x11/session/session.zig");
pub const propertyValue = session.propertyValue;
const types = @import("infrastructure/ui/platform/x11/session/types.zig");
pub const Error = types.Error;
pub const Kind = types.Kind;
pub const Options = types.Options;
pub const Session = types.Session;
pub const System = types.System;
