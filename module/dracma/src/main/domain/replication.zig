//! Every change of a ledger as an event, and the state as their reduction: `event`, `hlc`, `replica`, `reduce`,
//! `validation` and `snapshot`.
//!
//! The public API of `replication`: the files of `replication/` are private, and the build refuses them to the rest of the
//! code (`layer`).
pub const event = @import("domain/replication/event.zig");
pub const hlc = @import("domain/replication/hlc.zig");
pub const reduce = @import("domain/replication/reduce.zig");
pub const replica = @import("domain/replication/replica.zig");
pub const snapshot = @import("domain/replication/snapshot.zig");
pub const validation = @import("domain/replication/validation.zig");
