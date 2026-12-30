//! The functions of the port `Connection`: each hands the call to the adapter of the provider, with what is the same in any
//! of them (the log of a statement, its time).
const statement_log = @import("persistence/driver/statement_log.zig");
const types = @import("persistence/driver/types.zig");
const time = @import("time.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.persistence.driver";

/// The same with no limit once connected, for what takes as long as it takes (a migration).
pub fn unlimited(self: types.Timeouts) types.Timeouts {
    return .{ .connect_ms = self.connect_ms, .statement_ms = 0, .response_ms = 0, .idle_transaction_ms = 0 };
}

/// The rows must be read to the end, or `finish`ed, before the next query.
pub fn query(self: *types.Connection, sql: []const u8, params: []const types.Param) !types.Rows {
    const started: time.clock.Stopwatch = .start();
    if (!self.broken) statement_log.sent(sql, params);
    try self.vtable.query(self, sql, params);
    return .{ .connection = self, .started = started };
}

pub fn exec(self: *types.Connection, sql: []const u8, params: []const types.Param) !void {
    var rows = try self.query(sql, params);
    while (try rows.next()) |_| {}
}

/// Runs one or more statements, with no parameters, whose rows are dropped (the script of a migration). The first error
/// stops it; outside `begin`, the server undoes what it had done of it.
pub fn script(self: *types.Connection, sql: []const u8) !void {
    const started: time.clock.Stopwatch = .start();
    if (!self.broken) statement_log.sent(sql, &.{});
    try self.vtable.script(self, sql);
    started.verbose(module_name, "script ({d} bytes)", .{sql.len});
}

/// Other limits from now on (`connect_ms` is the one of the next `ping`).
pub fn setTimeouts(self: *types.Connection, timeouts: types.Timeouts) !void {
    try self.vtable.setTimeouts(self, timeouts);
}

/// Whether the server still answers, waiting no longer than to connect: an idle connection whose server vanished
/// must not hold who asked for one.
pub fn ping(self: *types.Connection) !void {
    try self.vtable.ping(self);
}

pub fn close(self: *types.Connection) void {
    self.vtable.close(self);
}

pub fn lastMessage(self: *const types.Connection) []const u8 {
    return self.message_buffer[0..self.message_len];
}

/// The SQLSTATE of the last error the server sent: what kind of error it was.
pub fn lastCode(self: *const types.Connection) []const u8 {
    return self.code_buffer[0..self.code_len];
}
