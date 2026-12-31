//! The types of `replication/hlc`.
const clock_of = @import("domain/replication/hlc/clock.zig");

/// Compares, as a `u64`, by wall time and then counter.
pub const Hlc = packed struct(u64) {
    counter: u16 = 0,
    wall_ms: u48 = 0,

    pub const value = clock_of.value;
};

/// The clock of a device: each stamp it gives is after all it gave or witnessed, even when the wall clock goes back.
pub const Clock = struct {
    last: Hlc = .{},

    pub const tick = clock_of.tick;
    pub const witness = clock_of.witness;
    pub const next = clock_of.next;
};
