//! The stamps of a device.
const std = @import("std");

const types = @import("domain/replication/hlc/types.zig");
const Clock = types.Clock;
const Hlc = types.Hlc;

pub fn value(self: Hlc) u64 {
    return @bitCast(self);
}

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

pub fn next(counter: u16) error{ClockOverflow}!u16 {
    return std.math.add(u16, counter, 1) catch error.ClockOverflow;
}
