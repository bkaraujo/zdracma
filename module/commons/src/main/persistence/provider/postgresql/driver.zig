//! The functions of `PgConnection`, the adapter of the port `Connection` over a minimal PostgreSQL client (protocol 3.0):
//! SCRAM-SHA-256, the extended query with text parameters, rows read in place.
//!
//! Nothing is allocated per query: a `Row` points into the read buffer. On Linux the socket is non-blocking: a query that
//! waits for the server inside a `Fiber` parks it on the `Reactor`, so the thread serves other requests meanwhile, and
//! `poll`s outside one. No wait there is forever (`Timeouts`): a server that vanished without closing the connection breaks
//! it, and a broken connection fails every later call at once. Elsewhere only the server's own limit of a statement holds.
const std = @import("std");
const Allocator = std.mem.Allocator;

const logger = @import("logger.zig");
const driver = @import("persistence/driver/types.zig");
const messages = @import("persistence/provider/postgresql/messages.zig");
const types = @import("persistence/provider/postgresql/types.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.persistence.provider.postgresql";

/// A session with the server, by its port; `close` ends and frees it.
pub fn open(gpa: Allocator, io: std.Io, options: types.Options) !*driver.Connection {
    logger.verbose(module_name, "conn opening", .{});
    const self = try gpa.create(types.PgConnection);
    errdefer gpa.destroy(self);
    self.* = .{
        .connection = .{ .vtable = &types.PgConnection.vtable, .timeouts = options.timeouts },
        .gpa = gpa,
        .io = io,
        .transport = try types.Transport.open(io, options),
    };
    errdefer self.transport.close(io);
    self.transport.attach(io, &self.read_buffer, &self.write_buffer);
    establish(self, options) catch |err| {
        return if (std.mem.eql(u8, self.connection.lastCode(), "53300")) types.Error.TooManyConnections else err;
    };
    self.transport.patience(options.timeouts.response_ms);
    logger.debug(module_name, "connection opened", .{});
    return &self.connection;
}

/// The adapter whose port is `connection`, which must be one that `open` answered.
pub fn of(connection: *driver.Connection) *types.PgConnection {
    return @alignCast(@fieldParentPtr("connection", connection));
}

fn establish(self: *types.PgConnection, options: types.Options) !void {
    const authentication = @import("persistence/provider/postgresql/authentication.zig");
    try authentication.startup(self, options);
    try authentication.authenticate(self, options);
    try messages.drain(self);
}

/// `statement_ms` and `idle_transaction_ms` are the `statement_timeout` (SQLSTATE `57014`) and the
/// `idle_in_transaction_session_timeout` of the session.
pub fn setTimeouts(port: *driver.Connection, timeouts: driver.Timeouts) anyerror!void {
    var text: [2][10]u8 = undefined;
    const statement = try std.fmt.bufPrint(&text[0], "{d}", .{timeouts.statement_ms});
    const idle = try std.fmt.bufPrint(&text[1], "{d}", .{timeouts.idle_transaction_ms});
    const sql = "select set_config('statement_timeout', $1, false), set_config('idle_in_transaction_session_timeout', $2, false)";
    try port.exec(sql, &.{ statement, idle });
    port.timeouts = timeouts;
    of(port).transport.patience(timeouts.response_ms);
}

pub fn ping(port: *driver.Connection) anyerror!void {
    const self = of(port);
    self.transport.patience(port.timeouts.connect_ms);
    defer self.transport.patience(port.timeouts.response_ms);
    try port.exec("select 1", &.{});
}

pub fn close(port: *driver.Connection) void {
    const self = of(port);
    logger.verbose(module_name, "conn closing", .{});
    if (!port.broken) terminate(self) catch {};
    self.transport.close(self.io);
    self.gpa.destroy(self);
    logger.debug(module_name, "connection closed", .{});
}

pub fn query(port: *driver.Connection, sql: []const u8, params: []const driver.Param) anyerror!void {
    const self = of(port);
    send(self, sql, params) catch return messages.lost(self);
}

/// With the simple query.
pub fn script(port: *driver.Connection, sql: []const u8) anyerror!void {
    const self = of(port);
    if (std.mem.indexOfScalar(u8, sql, 0) != null) return types.Error.Protocol;
    sendScript(self, sql) catch return messages.lost(self);
    try settle(self);
}

fn sendScript(self: *types.PgConnection, sql: []const u8) !void {
    if (self.connection.broken) return types.Error.ConnectionLost;
    const w = &self.transport.writer.interface;
    try messages.header(w, 'Q', sql.len + 1);
    try w.writeAll(sql);
    try w.writeByte(0);
    try w.flush();
}

/// Reads up to `ReadyForQuery` past an error, which the simple query sends before it: the error is answered after.
fn settle(self: *types.PgConnection) !void {
    var failure: ?types.Error = null;
    while (true) {
        const message = try messages.receive(self);
        switch (message.tag) {
            'Z' => {
                messages.ready(self, message.body);
                if (failure) |found| return found;
                return;
            },
            'E' => failure = messages.refused(self, message.body),
            else => {},
        }
    }
}

/// On a broken connection nothing goes out: its answer would be waited for in vain, or be of an older query.
fn send(self: *types.PgConnection, sql: []const u8, params: []const driver.Param) !void {
    if (self.connection.broken) return types.Error.ConnectionLost;
    const w = &self.transport.writer.interface;
    try messages.header(w, 'P', 1 + sql.len + 1 + 2);
    try w.writeByte(0);
    try w.writeAll(sql);
    try w.writeByte(0);
    try w.writeInt(u16, 0, .big);
    try messages.bind(w, params);
    try messages.header(w, 'E', 1 + 4);
    try w.writeByte(0);
    try w.writeInt(u32, 0, .big);
    try messages.header(w, 'S', 0);
    try w.flush();
}

fn terminate(self: *types.PgConnection) !void {
    logger.verbose(module_name, "conn terminating", .{});
    try messages.header(&self.transport.writer.interface, 'X', 0);
    try self.transport.writer.interface.flush();
}
