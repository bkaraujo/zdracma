//! The functions of `Rows` and `Row`: the answer of a query, as the adapter reads it.
const types = @import("persistence/driver/types.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.persistence.driver";

pub fn next(self: *types.Rows) !?types.Row {
    if (self.done) return null;
    const vtable = self.connection.vtable;
    const data = vtable.next(self.connection) catch |err| {
        // The statement ended with the error, unless the connection was lost: that one fails every call.
        self.done = !self.connection.broken;
        return err;
    };
    if (data) |found| return .{ .vtable = vtable, .data = found };
    self.done = true;
    self.started.trace(module_name, "query", .{});
    return null;
}

/// Drops what is left; the error among it, which may undo what the statement did (a constraint checked at its end), is
/// answered. For who read the rows it wanted of a statement that writes.
pub fn end(self: *types.Rows) !void {
    while (try self.next()) |_| {}
}

/// Drops what is left, an error included: for a `defer`, when what matters was read or already failed.
pub fn finish(self: *types.Rows) void {
    while (self.next() catch null) |_| {}
}

pub fn get(self: types.Row, column: usize) ?[]const u8 {
    return self.vtable.cell(self.data, column);
}

pub fn text(self: types.Row, column: usize) []const u8 {
    return self.get(column) orelse "";
}
