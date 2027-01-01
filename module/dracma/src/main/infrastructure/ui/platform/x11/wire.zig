//! The X11 wire format, with no socket: requests are written to an `Outbox`, bytes read from the socket go to an
//! `Inbox` that cuts them into messages. Everything is in this machine's byte order, which the client says it speaks in
//! the setup. A request is its opcode, a byte, its length in 4-byte words and its fields, padded to a word; the server
//! counts the requests (the sequence number its replies, errors and events carry). What it sends is the setup's
//! answer first, then 32-byte events and errors, and replies of 32 bytes and more.
//!
//! The interface of `platform/x11/wire/`, for the rest of `platform/`.
const types = @import("infrastructure/ui/platform/x11/wire/types.zig");
pub const Inbox = types.Inbox;
pub const Outbox = types.Outbox;
const wire = @import("infrastructure/ui/platform/x11/wire/wire.zig");
pub const padding = wire.padding;
pub const read16 = wire.read16;
pub const read32 = wire.read32;
pub const readSigned16 = wire.readSigned16;
