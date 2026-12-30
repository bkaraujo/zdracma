//! The functions of `PgExecutor`, the port `Executor` over a PostgreSQL connection of the pool: one statement at a time,
//! the way the driver works.
const types = @import("persistence/provider/postgresql/types.zig");
const repository = @import("persistence/repository/types.zig");

/// Valid while `self` is.
pub fn executor(self: *types.PgExecutor) repository.Executor {
    return .{ .context = self, .query_fn = query, .exec_fn = exec };
}

// coverage: off
fn query(context: *anyopaque, sql: []const u8, params: []const repository.Param) anyerror!repository.Cursor {
    const self: *types.PgExecutor = @ptrCast(@alignCast(context));
    self.rows = try self.connection.query(sql, params);
    return .{ .context = self, .next_fn = next, .finish_fn = finish };
}

// coverage: off
fn exec(context: *anyopaque, sql: []const u8, params: []const repository.Param) anyerror!void {
    const self: *types.PgExecutor = @ptrCast(@alignCast(context));
    try self.connection.exec(sql, params);
}

// coverage: off
fn next(context: *anyopaque, cells: []repository.Cell) anyerror!bool {
    const self: *types.PgExecutor = @ptrCast(@alignCast(context));
    const row = try self.rows.next() orelse return false;
    for (cells, 0..) |*cell, column| cell.* = row.get(column);
    return true;
}

// coverage: off
fn finish(context: *anyopaque) void {
    const self: *types.PgExecutor = @ptrCast(@alignCast(context));
    self.rows.finish();
}
