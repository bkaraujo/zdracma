//! Reading the clock, in each unit.
const std = @import("std");
const builtin = @import("builtin");

/// Nanoseconds of a clock that only goes forward; a microsecond where the platform has none here, so a timer still
/// starts. It is the real clock, for what depends on the time (the expiry of a cache); to mark code, use a `Stopwatch`.
pub fn nanos() i64 {
    if (builtin.os.tag != .linux) return std.time.ns_per_us;
    var time: std.os.linux.timespec = undefined;
    _ = std.os.linux.clock_gettime(.MONOTONIC, &time);
    return @as(i64, time.sec) * std.time.ns_per_s + time.nsec;
}

/// Microseconds of the same clock.
pub fn micros() i64 {
    return @divTrunc(nanos(), std.time.ns_per_us);
}

/// Milliseconds of the same clock.
pub fn millis() i64 {
    return @divTrunc(nanos(), std.time.ns_per_ms);
}

/// Seconds of the same clock.
pub fn seconds() i64 {
    return @divTrunc(nanos(), std.time.ns_per_s);
}
