const std = @import("std");

test "the pg driver reports a server that cannot be reached" {
    const pg_driver = @import("persistence/pooling/pg_driver.zig");
    var source = pg_driver.Source{
        .gpa = std.testing.allocator,
        .io = std.testing.io,
        .options = .{ .host = "127.0.0.1", .port = 1, .database = "none", .user = "none", .password = "none" },
    };

    const pool = @import("persistence/pooling/pool.zig");
    var p = pool.Pool.init(std.testing.allocator, std.testing.io, pg_driver.driver(&source), .{ .acquire_timeout_ms = 100 });
    defer p.deinit();
    try std.testing.expectError(error.OpenFailed, p.acquire());
    try std.testing.expectEqual(0, p.size());
}
