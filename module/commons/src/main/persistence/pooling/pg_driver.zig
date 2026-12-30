//! PostgreSQL connections for an `ObjectPool`: `Pool.init(gpa, io, "main", pg_driver.factory(&source), settings)`.

const std = @import("std");

const object_pool = @import("concurrency/object_pool.zig");
const pg = @import("persistence/driver/postgresql.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.persistence.pooling";

/// The pool of PostgreSQL connections.
pub const Pool = object_pool.ObjectPool(pg.Connection);

/// What `create` needs; it must outlive the pool.
pub const Source = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    options: pg.Options,
    /// The last connection asked for could not be opened: said in the log once, not at each try.
    failing: std.atomic.Value(bool) = .init(false),
    /// The last one asked for was refused because the server takes no more: the pool then waits for one of its own.
    crowded: std.atomic.Value(bool) = .init(false),
};

pub fn factory(source: *Source) object_pool.Factory(pg.Connection) {
    return .{
        .context = source,
        .create = &create,
        .destroy = &destroy,
        .valid = &valid,
        .sound = &sound,
        .crowded = &crowded,
        .noun = "connection",
    };
}

/// Opens a connection; null when the server cannot be reached (the success path needs a live server).
// coverage: off
pub fn create(context: *anyopaque) ?*pg.Connection {
    const source: *Source = @ptrCast(@alignCast(context));

    const logger = @import("logger.zig");
    const opened = pg.Connection.open(source.gpa, source.io, source.options) catch |err| {
        source.crowded.store(err == error.TooManyConnections, .monotonic);
        if (!source.failing.swap(true, .monotonic)) logger.warn(module_name, "connections cannot be opened: {t}", .{err});
        return null;
    };
    if (source.failing.load(.monotonic) and source.failing.swap(false, .monotonic)) logger.info(module_name, "connections open again", .{});
    return opened;
}

pub fn crowded(context: *anyopaque) bool {
    const source: *Source = @ptrCast(@alignCast(context));
    return source.crowded.load(.monotonic);
}

pub fn destroy(_: *anyopaque, conn: *pg.Connection) void {
    conn.close();
}

/// Whether a connection given back can serve another: whole, and out of any transaction. Asks nothing of the server.
pub fn sound(_: *anyopaque, conn: *pg.Connection) bool {
    return !conn.broken and conn.status == 'I';
}

/// A connection that is idle and still answers (`ping`).
// coverage: off
pub fn valid(context: *anyopaque, conn: *pg.Connection) bool {
    if (!sound(context, conn)) return false;
    conn.ping() catch return false;
    return true;
}
