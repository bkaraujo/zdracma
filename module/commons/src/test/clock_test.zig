const std = @import("std");

const time = @import("time.zig");

/// `read` is of the same clock as `nanos`, in units of `size` nanoseconds: it falls between two readings of it.
fn sameClock(read: *const fn () i64, size: i64) !void {
    const before = @divTrunc(time.clock.nanos(), size);
    const found = read();
    const after = @divTrunc(time.clock.nanos(), size);
    try std.testing.expect(before <= found and found <= after);
}

test "each unit reads the same clock, which only goes forward" {
    const first = time.clock.nanos();
    try std.testing.expect(first > 0);
    try std.testing.expect(time.clock.nanos() >= first);
    try sameClock(time.clock.micros, std.time.ns_per_us);
    try sameClock(time.clock.millis, std.time.ns_per_ms);
    try sameClock(time.clock.seconds, std.time.ns_per_s);
}
