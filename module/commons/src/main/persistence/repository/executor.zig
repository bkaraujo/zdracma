//! Driven port of the repositories: runs a statement of text parameters and walks the rows it answers. One cursor at a
//! time per executor; the cells of a row live until the next call. The adapter over a driver is `pg_executor.zig`.

/// A text parameter; null is SQL `NULL`.
pub const Param = ?[]const u8;

/// The text of a column of a row; null is SQL `NULL`.
pub const Cell = ?[]const u8;

/// The rows of the statement under way; `context` is the state of the adapter.
pub const Cursor = struct {
    context: *anyopaque,
    next_fn: *const fn (context: *anyopaque, cells: []Cell) anyerror!bool,
    finish_fn: *const fn (context: *anyopaque) void,

    /// Puts the next row in `cells` (as many cells as columns it asks); false when there are no more.
    pub fn next(self: Cursor, cells: []Cell) !bool {
        return self.next_fn(self.context, cells);
    }

    /// Drops what is left; the executor can run another statement.
    pub fn finish(self: Cursor) void {
        self.finish_fn(self.context);
    }
};

/// Runs statements: `query` for those whose rows matter, `exec` for the others. `context` is the state of the adapter.
pub const Executor = struct {
    context: *anyopaque,
    query_fn: *const fn (context: *anyopaque, sql: []const u8, params: []const Param) anyerror!Cursor,
    exec_fn: *const fn (context: *anyopaque, sql: []const u8, params: []const Param) anyerror!void,

    pub fn query(self: Executor, sql: []const u8, params: []const Param) !Cursor {
        return self.query_fn(self.context, sql, params);
    }

    pub fn exec(self: Executor, sql: []const u8, params: []const Param) !void {
        return self.exec_fn(self.context, sql, params);
    }
};
