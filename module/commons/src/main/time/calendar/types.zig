//! The type of `time/calendar`. Its methods are in `today.zig`.
const std = @import("std");

const days = @import("time/calendar/today.zig");
const Zone = @import("time/zone.zig").Zone;

/// Tells the day of this device; in UTC unless it is given a `zone`.
pub const Calendar = struct {
    io: std.Io,
    zone: Zone = .utc,

    pub const today = days.today;
    pub const left = days.left;
};
