const std = @import("std");

test "the pg factory reports a server that cannot be reached" {
    const pg_driver = @import("persistence/pooling/pg_driver.zig");
    var source = pg_driver.Source{
        .gpa = std.testing.allocator,
        .io = std.testing.io,
        .options = .{ .host = "127.0.0.1", .port = 1, .database = "none", .user = "none", .password = "none" },
    };

    var p = try pg_driver.Pool.init(std.testing.allocator, std.testing.io, "test", pg_driver.factory(&source), .{ .acquire_timeout_ms = 100 });
    defer p.deinit();
    try std.testing.expectError(error.CreateFailed, p.acquire());
    try std.testing.expectEqual(0, p.size());
}

test "a connection that broke, or was left in a transaction, is not kept" {
    const pg = @import("persistence/driver/postgresql.zig");
    const pg_driver = @import("persistence/pooling/pg_driver.zig");
    const conn = try std.testing.allocator.create(pg.Connection);
    defer std.testing.allocator.destroy(conn);
    var nothing: u8 = 0;
    conn.broken = false;
    conn.status = 'I';
    try std.testing.expect(pg_driver.sound(&nothing, conn));
    conn.status = 'E';
    try std.testing.expect(!pg_driver.sound(&nothing, conn));
    conn.status = 'I';
    conn.broken = true;
    try std.testing.expect(!pg_driver.sound(&nothing, conn));
}
