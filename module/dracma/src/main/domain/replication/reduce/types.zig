//! The types of `replication/reduce`.

/// `.stale`: the event is before what was applied, so the state has to be reduced again.
pub const Received = enum { applied, repeated, foreign, stale };
