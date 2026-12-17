//! PostgreSQL connections for an `ObjectPool`: `Pool.init(gpa, io, "main", pg_driver.factory(&source), settings)`.

const std = @import("std");

const object_pool = @import("concurrency/object_pool.zig");
const pg = @import("persistence/driver/postgresql.zig");

/// The pool of PostgreSQL connections.
pub const Pool = object_pool.ObjectPool(pg.Connection);

/// What `create` needs; it must outlive the pool.
pub const Source = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    options: pg.Options,
};

pub fn factory(source: *Source) object_pool.Factory(pg.Connection) {
    return .{ .context = source, .create = &create, .destroy = &destroy, .valid = &valid, .noun = "connection" };
}

/// Opens a connection; null when the server cannot be reached (the success path needs a live server).
// coverage: off
pub fn create(context: *anyopaque) ?*pg.Connection {
    const source: *Source = @ptrCast(@alignCast(context));
    return pg.Connection.open(source.gpa, source.io, source.options) catch null;
}

pub fn destroy(_: *anyopaque, conn: *pg.Connection) void {
    conn.close();
}

/// A connection that is idle and answers `SELECT 1`.
// coverage: off
pub fn valid(_: *anyopaque, conn: *pg.Connection) bool {
    if (conn.broken or conn.status != 'I') return false;
    conn.exec("SELECT 1", &.{}) catch return false;
    return true;
}
