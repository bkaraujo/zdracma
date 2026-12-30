//! Hybrid logical clock (Kulkarni et al., 2014): the order of events of devices that don't share a clock.
const std = @import("std");

/// Compares, as a `u64`, by wall time and then counter.
pub const Hlc = packed struct(u64) {
    counter: u16 = 0,
    wall_ms: u48 = 0,

    pub fn value(self: Hlc) u64 {
        return @bitCast(self);
    }
};

/// The clock of a device: each stamp it gives is after all it gave or witnessed, even when the wall clock goes back.
pub const Clock = struct {
    last: Hlc = .{},

    /// The stamp of an event of this device.
    pub fn tick(self: *Clock, now_ms: u64) error{ClockOverflow}!Hlc {
        const wall: u48 = @max(self.last.wall_ms, @as(u48, @truncate(now_ms)));
        const counter = if (wall == self.last.wall_ms) try next(self.last.counter) else 0;
        self.last = .{ .wall_ms = wall, .counter = counter };
        return self.last;
    }

    /// Takes in the stamp of an event received, so that the next ones are after it.
    pub fn witness(self: *Clock, remote: Hlc, now_ms: u64) error{ClockOverflow}!Hlc {
        const wall: u48 = @max(self.last.wall_ms, remote.wall_ms, @as(u48, @truncate(now_ms)));
        var counter: u16 = 0;
        if (wall == self.last.wall_ms) counter = try next(self.last.counter);
        if (wall == remote.wall_ms) counter = @max(counter, try next(remote.counter));
        self.last = .{ .wall_ms = wall, .counter = counter };
        return self.last;
    }

    fn next(counter: u16) error{ClockOverflow}!u16 {
        return std.math.add(u16, counter, 1) catch error.ClockOverflow;
    }
};
