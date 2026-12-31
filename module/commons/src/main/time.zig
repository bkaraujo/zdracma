//! Time: `calendar`, the day of this device; `clock`, one that only goes forward, with the `Stopwatch` that marks code;
//! `date`, the civil days and months; `zone`, the time zone of this device.
//!
//! The public API of `time`: the files of `time/` are private.
pub const calendar = @import("time/calendar.zig");
pub const clock = @import("time/clock.zig");
pub const date = @import("time/date.zig");
pub const zone = @import("time/zone.zig");
