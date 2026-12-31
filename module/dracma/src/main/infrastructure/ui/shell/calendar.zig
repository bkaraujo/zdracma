//! The day of this device: the clock of the system in its time zone (`time.zone` of `commons`).
const std = @import("std");
const Io = std.Io;

const time = @import("commons/time.zig");
const date = @import("domain/shared.zig").date;

/// Tells the day of this device; in UTC unless it is given a `zone`.
pub const Calendar = struct {
    io: Io,
    zone: time.zone.Zone = .utc,

    pub fn today(self: Calendar) date.Date {
        return date.fromSerial(@intCast(@divFloor(self.local(), std.time.s_per_day)));
    }

    /// Milliseconds until the day turns.
    pub fn left(self: Calendar) i64 {
        return (std.time.s_per_day - @mod(self.local(), std.time.s_per_day)) * std.time.ms_per_s;
    }

    /// Seconds since 1970-01-01 as the clock on the wall shows them.
    fn local(self: Calendar) i64 {
        const now = Io.Clock.real.now(self.io).toSeconds();
        return now + self.zone.offset(now);
    }
};
