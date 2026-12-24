const std = @import("std");
const io = std.testing.io;

test "only so many are in at once; who waits too long gives up" {
    const Gate = @import("concurrency/gate.zig").Gate;
    var gate = try Gate.init(std.testing.allocator, io, "test", 2, 10);
    defer gate.deinit();
    const first = try gate.enter();
    const second = try gate.enter();
    try std.testing.expectError(error.Timeout, gate.enter());
    gate.leave(first);
    gate.leave(try gate.enter());
    gate.leave(second);
}
