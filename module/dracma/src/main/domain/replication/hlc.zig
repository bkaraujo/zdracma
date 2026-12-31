//! Hybrid logical clock (Kulkarni et al., 2014): the order of events of devices that don't share a clock.
//!
//! The interface of `replication/hlc/`, read as `replication.hlc`.
const types = @import("domain/replication/hlc/types.zig");
pub const Clock = types.Clock;
pub const Hlc = types.Hlc;
