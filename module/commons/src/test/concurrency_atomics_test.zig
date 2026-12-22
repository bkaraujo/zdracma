const std = @import("std");

test "lower keeps the smaller value, and tries again after a lost swap" {
    var value: std.atomic.Value(i64) = .init(10);

    const atomics = @import("concurrency/atomics.zig");
    try std.testing.expect(!atomics.lower(&value, 20));
    try std.testing.expectEqual(10, value.load(.monotonic));
    atomics.forced_failures.store(1, .monotonic);
    try std.testing.expect(atomics.lower(&value, 5));
    try std.testing.expectEqual(0, atomics.forced_failures.load(.monotonic));
    try std.testing.expectEqual(5, value.load(.monotonic));
}
