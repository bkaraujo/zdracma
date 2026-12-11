//! PostgreSQL connections for the pool: `Pool.init(gpa, io, pg_driver.driver(&source), settings)`.

const std = @import("std");
const pg = @import("persistence/driver/postgresql.zig");
const pool = @import("persistence/pooling/pool.zig");

/// What `open` needs; it must outlive the pool.
pub const Source = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    options: pg.Options,
};

pub fn driver(source: *Source) pool.Driver {
    return .{ .context = source, .open = &open, .close = &close, .valid = &valid };
}

/// The connection of a lease.
pub fn connection(lease: *const pool.Lease) *pg.Connection {
    return @ptrCast(@alignCast(lease.item));
}

/// Opens a connection; null when the server cannot be reached (the success path needs a live server).
// coverage: off
pub fn open(context: *anyopaque) ?*anyopaque {
    const source: *Source = @ptrCast(@alignCast(context));
    return pg.Connection.open(source.gpa, source.io, source.options) catch null;
}

pub fn close(_: *anyopaque, item: *anyopaque) void {
    const conn: *pg.Connection = @ptrCast(@alignCast(item));
    conn.close();
}

/// A connection that is idle and answers `SELECT 1`.
// coverage: off
pub fn valid(_: *anyopaque, item: *anyopaque) bool {
    const conn: *pg.Connection = @ptrCast(@alignCast(item));
    if (conn.broken or conn.status != 'I') return false;
    conn.exec("SELECT 1", &.{}) catch return false;
    return true;
}
