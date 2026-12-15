const std = @import("std");
const wire = @import("platform/linux/wayland/connection.zig");
const shm = @import("platform/linux/wayland/shm.zig");

test "a pool of no pixels, or of more than the protocol can say, is too large" {
    var c: wire.Connection = .{ .fd = -1 };
    var next: u32 = 2;
    try std.testing.expectError(error.TooLarge, shm.Pool.init(&c, &next, 5, 0, 10));
    try std.testing.expectError(error.TooLarge, shm.Pool.init(&c, &next, 5, 20000, 20000));
    var none: shm.Pool = .none;
    try none.destroy(&c);
    try std.testing.expectEqual(null, none.free());
    try std.testing.expect(!none.release(7));
}
