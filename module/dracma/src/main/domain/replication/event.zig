//! Every change of a ledger is an event; its state is the reduction of them. An event carries the whole entity.
//! The tags are the format on disk: never reuse one.
//!
//! The interface of `replication/event/`, read as `replication.event`.
const types = @import("domain/replication/event/types.zig");
pub const Closing = types.Closing;
pub const Event = types.Event;
pub const Header = types.Header;
pub const Key = types.Key;
pub const Payload = types.Payload;
pub const Seen = types.Seen;
