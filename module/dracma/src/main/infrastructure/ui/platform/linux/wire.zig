//! The Wayland wire format, with no socket: requests are written to an `Outbox`, bytes read from the socket go to an
//! `Inbox` that cuts them into messages. A message is a header (object id, then size and opcode in one word, native
//! endian) and its arguments in 4-byte words; file descriptors travel beside the bytes, not in them, and are taken in
//! the order of the messages that carry them.
//!
//! The interface of `platform/linux/wire/`, for the rest of `platform/`.
const inboxs = @import("infrastructure/ui/platform/linux/wire/inbox.zig");
pub const header_size = inboxs.header_size;
const types = @import("infrastructure/ui/platform/linux/wire/types.zig");
pub const Args = types.Args;
pub const Array = types.Array;
pub const Fd = types.Fd;
pub const Inbox = types.Inbox;
pub const Message = types.Message;
pub const Outbox = types.Outbox;
const wire = @import("infrastructure/ui/platform/linux/wire/wire.zig");
pub const max_message = wire.max_message;
