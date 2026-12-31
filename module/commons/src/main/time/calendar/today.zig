//! The functions of `time/calendar`.
const std = @import("std");

const Calendar = @import("time/calendar/types.zig").Calendar;
const date = @import("time/date.zig");

pub fn today(self: Calendar) date.Date {
    return date.fromSerial(@intCast(@divFloor(local(self), std.time.s_per_day)));
}

/// Milliseconds until the day turns.
pub fn left(self: Calendar) i64 {
    return (std.time.s_per_day - @mod(local(self), std.time.s_per_day)) * std.time.ms_per_s;
}

/// Seconds since 1970-01-01 as the clock on the wall shows them.
fn local(self: Calendar) i64 {
    const now = std.Io.Clock.real.now(self.io).toSeconds();
    return now + self.zone.offset(now);
}
