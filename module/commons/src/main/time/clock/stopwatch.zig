//! Marking code with the clock.
// coverage: off
const logger = @import("logger.zig");
const micros = @import("time/clock/clock.zig").micros;
const types = @import("time/clock/types.zig");
const Stopwatch = types.Stopwatch;
const enabled = types.enabled;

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
