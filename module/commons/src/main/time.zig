//! Time: `clock`, one that only goes forward, with the `Stopwatch` that marks code; `zone`, the time zone of this device.
//!
//! The public API of `time`: the files of `time/` are private.
pub const clock = @import("time/clock.zig");
pub const zone = @import("time/zone.zig");
