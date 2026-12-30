const std = @import("std");

test "the pg factory reports a server that cannot be reached" {
    const pg = @import("persistence.zig").postgresql;
    var source = pg.PoolSource{
        .gpa = std.testing.allocator,
        .io = std.testing.io,
        .options = .{ .host = "127.0.0.1", .port = 1, .database = "none", .user = "none", .password = "none" },
    };

    var p = try pg.Pool.init(std.testing.allocator, std.testing.io, "test", pg.poolFactory(&source), .{ .acquire_timeout_ms = 100 });
    defer p.deinit();
    try std.testing.expectError(error.CreateFailed, p.acquire());
    try std.testing.expectEqual(0, p.size());
}

test "a connection that broke, or was left in a transaction, is not kept" {
    const factories = @import("persistence/provider/postgresql/pool.zig");
    const conn = try std.testing.allocator.create(@import("persistence.zig").Connection);
    defer std.testing.allocator.destroy(conn);
    var nothing: u8 = 0;
    conn.broken = false;
    conn.transaction = .none;
    try std.testing.expect(factories.sound(&nothing, conn));
    conn.transaction = .failed;
    try std.testing.expect(!factories.sound(&nothing, conn));
    conn.transaction = .none;
    conn.broken = true;
    try std.testing.expect(!factories.sound(&nothing, conn));
}
