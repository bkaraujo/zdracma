//! The port `Executor` over a PostgreSQL connection of the pool: one statement at a time, the way the driver works.
const pg = @import("persistence/driver/postgresql.zig");
const executors = @import("persistence/repository/executor.zig");

/// The adapter; `rows` are those of the last `query`, which its cursor walks, so it must not move meanwhile.
/// It does not own the connection.
pub const PgExecutor = struct {
    connection: *pg.Connection,
    rows: pg.Rows = undefined,

    /// Valid while `self` is.
    pub fn executor(self: *PgExecutor) executors.Executor {
        return .{ .context = self, .query_fn = query, .exec_fn = exec };
    }

    // coverage: off
    fn query(context: *anyopaque, sql: []const u8, params: []const executors.Param) anyerror!executors.Cursor {
        const self: *PgExecutor = @ptrCast(@alignCast(context));
        self.rows = try self.connection.query(sql, params);
        return .{ .context = self, .next_fn = next, .finish_fn = finish };
    }

    // coverage: off
    fn exec(context: *anyopaque, sql: []const u8, params: []const executors.Param) anyerror!void {
        const self: *PgExecutor = @ptrCast(@alignCast(context));
        try self.connection.exec(sql, params);
    }

    // coverage: off
    fn next(context: *anyopaque, cells: []executors.Cell) anyerror!bool {
        const self: *PgExecutor = @ptrCast(@alignCast(context));
        const row = try self.rows.next() orelse return false;
        for (cells, 0..) |*cell, column| cell.* = row.get(column);
        return true;
    }

    // coverage: off
    fn finish(context: *anyopaque) void {
        const self: *PgExecutor = @ptrCast(@alignCast(context));
        self.rows.finish();
    }
};
