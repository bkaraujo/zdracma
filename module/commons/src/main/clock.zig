//! The clock: a time that only goes forward, read with no allocation and no `Io`, with the precision of a microsecond.
//!
//! `Stopwatch` is for marking code: `var watch: clock.Stopwatch = .start();` marks, `watch.elapsed()` is the time since
//! the mark, `watch.lap()` is the time since the last mark and marks again, and `watch.trace(...)` logs what was done
//! with its time. Compiled in a release mode (`enabled` is false) it is a no-op: it holds nothing, reads no clock and
//! logs nothing, so the marks may stay in the code.
// coverage: off
const std = @import("std");
const builtin = @import("builtin");

const logger = @import("logger.zig");

/// Whether the stopwatches measure: only when compiled in debug mode.
pub const enabled = builtin.mode == .debug;

/// Microseconds of a clock that only goes forward; 1 where the platform has none here, so a timer still starts. It is
/// the real clock, for what depends on the time (the expiry of a cache); to mark code, use a `Stopwatch`.
pub fn micros() i64 {
    if (builtin.os.tag != .linux) return 1;
    var time: std.os.linux.timespec = undefined;
    _ = std.os.linux.clock_gettime(.MONOTONIC, &time);
    return @as(i64, time.sec) * 1_000_000 + @divTrunc(time.nsec, 1000);
}

/// Milliseconds of the same clock.
pub fn millis() i64 {
    return @divTrunc(micros(), 1000);
}

/// A mark in time, in microseconds of `micros`; a type of no size when `enabled` is false.
pub const Stopwatch = struct {
    at: if (enabled) i64 else void,

    /// Marks now.
    pub fn start() Stopwatch {
        return .{ .at = if (enabled) micros() else {} };
    }

    /// Microseconds since the mark; 0 when it does not measure.
    pub fn elapsed(self: Stopwatch) i64 {
        return if (enabled) micros() - self.at else 0;
    }

    /// Microseconds since the last mark, and marks again; 0 when it does not measure.
    pub fn lap(self: *Stopwatch) i64 {
        if (!enabled) return 0;
        const now = micros();
        defer self.at = now;
        return now - self.at;
    }

    /// Logs `fmt` with `args` and, after it, " in N us": the time since the mark.
    pub fn trace(self: Stopwatch, scope: []const u8, comptime fmt: []const u8, args: anytype) void {
        if (enabled) logger.trace(scope, fmt ++ " in {d} us", args ++ .{self.elapsed()});
    }

    /// As `trace`, at the verbose level.
    pub fn verbose(self: Stopwatch, scope: []const u8, comptime fmt: []const u8, args: anytype) void {
        if (enabled) logger.verbose(scope, fmt ++ " in {d} us", args ++ .{self.elapsed()});
    }

    /// As `trace`, at the debug level, which is said even where it does not measure: then without the time.
    pub fn debug(self: Stopwatch, scope: []const u8, comptime fmt: []const u8, args: anytype) void {
        if (enabled) logger.debug(scope, fmt ++ " in {d} us", args ++ .{self.elapsed()}) else logger.debug(scope, fmt, args);
    }
};
