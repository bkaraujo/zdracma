//! A ledger as one device sees it: the state, and what merging events needs to remember.
//!
//! The interface of `replication/replica/`, read as `replication.replica`.
const types = @import("domain/replication/replica/types.zig");
pub const Replica = types.Replica;
pub const Stamp = types.Stamp;
