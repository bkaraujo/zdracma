//! The functions of the port `Executor` and of its `Cursor`: each hands the call to the adapter of a provider.
const types = @import("persistence/repository/types.zig");

pub fn query(self: types.Executor, sql: []const u8, params: []const types.Param) !types.Cursor {
    return self.query_fn(self.context, sql, params);
}

pub fn exec(self: types.Executor, sql: []const u8, params: []const types.Param) !void {
    return self.exec_fn(self.context, sql, params);
}

/// Puts the next row in `cells` (as many cells as columns it asks); false when there are no more.
pub fn next(self: types.Cursor, cells: []types.Cell) !bool {
    return self.next_fn(self.context, cells);
}

/// Drops what is left; the executor can run another statement.
pub fn finish(self: types.Cursor) void {
    self.finish_fn(self.context);
}
