//! The factory of the `Pool` of connections: `pg.Pool.init(gpa, io, "main", pg.poolFactory(&source), settings)`.
const concurrency = @import("concurrency.zig");
const driver = @import("persistence/driver/types.zig");
const types = @import("persistence/provider/postgresql/types.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.persistence.provider.postgresql";

pub fn factory(source: *types.PoolSource) concurrency.Factory(driver.Connection) {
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
pub fn create(context: *anyopaque) ?*driver.Connection {
    const source: *types.PoolSource = @ptrCast(@alignCast(context));

    const logger = @import("logger.zig");
    const opened = types.PgConnection.open(source.gpa, source.io, source.options) catch |err| {
        source.crowded.store(err == error.TooManyConnections, .monotonic);
        if (!source.failing.swap(true, .monotonic)) logger.warn(module_name, "connections cannot be opened: {t}", .{err});
        return null;
    };
    if (source.failing.load(.monotonic) and source.failing.swap(false, .monotonic)) logger.info(module_name, "connections open again", .{});
    return opened;
}

pub fn crowded(context: *anyopaque) bool {
    const source: *types.PoolSource = @ptrCast(@alignCast(context));
    return source.crowded.load(.monotonic);
}

pub fn destroy(_: *anyopaque, conn: *driver.Connection) void {
    conn.close();
}

/// Whether a connection given back can serve another: whole, and out of any transaction. Asks nothing of the server.
pub fn sound(_: *anyopaque, conn: *driver.Connection) bool {
    return !conn.broken and conn.transaction == .none;
}

/// A connection that is idle and still answers (`ping`).
// coverage: off
pub fn valid(context: *anyopaque, conn: *driver.Connection) bool {
    if (!sound(context, conn)) return false;
    conn.ping() catch return false;
    return true;
}
