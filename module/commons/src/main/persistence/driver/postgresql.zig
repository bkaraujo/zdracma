//! Minimal PostgreSQL client (protocol 3.0): SCRAM-SHA-256, the extended query with text parameters, rows read in place.
//!
//! One `Connection` per thread or fiber at a time. Nothing is allocated per query: a `Row` points into the read buffer
//! and lives until the next call. On Linux the socket is non-blocking: a query that waits for the server inside a
//! `Fiber` parks it on the `Reactor`, so the thread serves other requests meanwhile, and `poll`s outside one.
//! No wait there is forever (`Timeouts`): a server that vanished without closing the connection breaks it, and a broken
//! connection fails every later call at once. Elsewhere only the server's own limit of a statement holds.

const std = @import("std");
const Allocator = std.mem.Allocator;
const net = std.Io.net;

const clock = @import("clock.zig");
const concurrency = @import("concurrency.zig");
const scram = @import("cripto/scram.zig");
const logger = @import("logger.zig");
const statement_log = @import("persistence/driver/statement_log.zig");

/// Protocol 3.0, as the startup message has it: the major version in the high 16 bits, the minor in the low ones.
const protocol_version = 196608;
/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.persistence.driver";

/// Where to connect and as whom; the texts are only read while the connection opens. `schema` is the `search_path`.
pub const Options = struct {
    host: []const u8 = "localhost",
    port: u16 = 5432,
    database: []const u8,
    user: []const u8,
    password: []const u8,
    schema: []const u8 = "public",
    timeouts: Timeouts = .{},
};

/// How long to wait for the server, in milliseconds; 0 is no limit.
pub const Timeouts = struct {
    /// To connect, for each answer until the session is open, and for a `ping`.
    connect_ms: u32 = 5_000,
    /// The `statement_timeout` of the session: the server cancels a statement past it (SQLSTATE `57014`), and the
    /// connection goes on.
    statement_ms: u32 = 30_000,
    /// For the server to say something while it owes an answer; past it, the connection is lost. Above `statement_ms`, so
    /// that a server that is alive answers first.
    response_ms: u32 = 40_000,
    /// The `idle_in_transaction_session_timeout` of the session: the server closes one that keeps a transaction open and
    /// asks nothing for this long, so what died in the middle of it lets go of its locks.
    idle_transaction_ms: u32 = 60_000,

    /// The same with no limit once connected, for what takes as long as it takes (a migration).
    pub fn unlimited(self: Timeouts) Timeouts {
        return .{ .connect_ms = self.connect_ms, .statement_ms = 0, .response_ms = 0, .idle_transaction_ms = 0 };
    }
};

/// The server watches the connection as `Socket.connect` does on this side: a client that vanished (the machine off, the
/// network cut) loses its session in about a minute, and with it its locks and the claim on the database, instead of the
/// two hours of the system. A connection of a Unix socket ignores them.
const watched = "tcp_keepalives_idle\x0030\x00tcp_keepalives_interval\x0010\x00tcp_keepalives_count\x003\x00tcp_user_timeout\x0060000\x00";

/// A text parameter; null is SQL `NULL`.
pub const Param = ?[]const u8;

/// `AuthenticationFailed`: the server did not take the user and the password (SQLSTATE `28P01` or `28000`), or did not
/// prove it knows the password. `UnsupportedAuthentication`: one this client has not, or the password asked in clear by a
/// server that is not on this machine. `TooManyConnections`: the server, the database or the user has no room for one more
/// (SQLSTATE `53300`).
pub const Error = error{ Postgres, ConnectionLost, Protocol, UnsupportedAuthentication, AuthenticationFailed, TooManyConnections };

/// A message of the server; `body` is a slice of the read buffer, valid until the next one is read.
const Message = struct { tag: u8, body: []const u8 };

/// How a connection reaches the server: a non-blocking `Socket` where fibers run, a `std.Io` stream elsewhere.
const Transport = if (concurrency.fibers_supported) Native else Portable;

/// Over a `Socket`, which gives up after the patience set.
const Native = struct {
    socket: concurrency.Socket,
    reader: concurrency.Socket.Reader = undefined,
    writer: concurrency.Socket.Writer = undefined,

    fn open(io: std.Io, options: Options) !Native {
        return .{ .socket = try concurrency.Socket.connect(io, options.host, options.port, options.timeouts.connect_ms) };
    }

    /// The longest wait from now on, in milliseconds; 0 is no limit.
    fn patience(self: *Native, timeout_ms: u32) void {
        self.socket.timeout_ms = timeout_ms;
    }

    /// Once the transport is where it stays.
    fn attach(self: *Native, _: std.Io, read_buffer: []u8, write_buffer: []u8) void {
        self.reader = self.socket.reader(read_buffer);
        self.writer = self.socket.writer(write_buffer);
    }

    fn close(self: *Native, _: std.Io) void {
        self.socket.close();
    }
};

/// Over a stream of `std.Io`, which waits with no limit.
const Portable = struct {
    stream: net.Stream,
    reader: net.Stream.Reader = undefined,
    writer: net.Stream.Writer = undefined,

    // coverage: off
    fn open(io: std.Io, options: Options) !Portable {
        return .{ .stream = try connect(io, options.host, options.port) };
    }

    /// `std.Io` streams have no timeout yet.
    fn patience(_: *Portable, _: u32) void {}

    // coverage: off
    fn attach(self: *Portable, io: std.Io, read_buffer: []u8, write_buffer: []u8) void {
        self.reader = self.stream.reader(io, read_buffer);
        self.writer = self.stream.writer(io, write_buffer);
    }

    // coverage: off
    fn close(self: *Portable, io: std.Io) void {
        self.stream.close(io);
    }
};

/// How far SCRAM went. Once it begins the server has to prove it knows the password too: one that skips a step, or asks
/// for the password in clear, is refused.
const Proof = enum {
    none,
    first,
    final,
    proven,

    /// After `step`, the code of an authentication message; null when it is out of its turn.
    fn after(self: Proof, step: u32) ?Proof {
        return switch (step) {
            0 => if (self == .none or self == .proven) self else null,
            10 => if (self == .none) .first else null,
            11 => if (self == .first) .final else null,
            12 => if (self == .final) .proven else null,
            else => if (self == .none) self else null,
        };
    }
};

/// A session with the server, on the heap from `open` to `close`: the transport reads and writes in its buffers.
pub const Connection = struct {
    gpa: Allocator,
    io: std.Io,
    transport: Transport,
    timeouts: Timeouts,
    read_buffer: [16 * 1024]u8 = undefined,
    write_buffer: [4 * 1024]u8 = undefined,
    /// The stream cannot be used anymore: open another connection.
    broken: bool = false,
    /// The server checked the password to open it. One that trusts who connects (`trust` in `pg_hba.conf`) opens with any
    /// password, which then proves nothing about who gave it.
    password_checked: bool = false,
    /// As of the last `ReadyForQuery`: `I` idle, `T` in a transaction, `E` in a failed one.
    status: u8 = 'I',
    /// The transaction levels open, and whether one of them gave up.
    depth: u16 = 0,
    rollback_only: bool = false,
    /// The last error the server sent, and its SQLSTATE (`28P01`, `23505`...; empty when it sent none).
    message_buffer: [256]u8 = undefined,
    message_len: usize = 0,
    code_buffer: [5]u8 = undefined,
    code_len: usize = 0,

    pub fn open(gpa: Allocator, io: std.Io, options: Options) !*Connection {
        logger.verbose(module_name, "conn opening", .{});
        const self = try gpa.create(Connection);
        errdefer gpa.destroy(self);
        self.* = .{ .gpa = gpa, .io = io, .transport = try Transport.open(io, options), .timeouts = options.timeouts };
        errdefer self.transport.close(io);
        self.transport.attach(io, &self.read_buffer, &self.write_buffer);
        self.establish(options) catch |err| {
            return if (std.mem.eql(u8, self.lastCode(), "53300")) Error.TooManyConnections else err;
        };
        self.transport.patience(self.timeouts.response_ms);
        logger.debug(module_name, "connection opened", .{});
        return self;
    }

    fn establish(self: *Connection, options: Options) !void {
        try self.startup(options);
        try self.authenticate(options);
        try self.drain();
    }

    /// Other limits from now on (`connect_ms` is the one of the next `ping`).
    pub fn setTimeouts(self: *Connection, timeouts: Timeouts) !void {
        var text: [2][10]u8 = undefined;
        const statement = try std.fmt.bufPrint(&text[0], "{d}", .{timeouts.statement_ms});
        const idle = try std.fmt.bufPrint(&text[1], "{d}", .{timeouts.idle_transaction_ms});
        const sql = "select set_config('statement_timeout', $1, false), set_config('idle_in_transaction_session_timeout', $2, false)";
        try self.exec(sql, &.{ statement, idle });
        self.timeouts = timeouts;
        self.transport.patience(timeouts.response_ms);
    }

    /// Whether the server still answers, waiting no longer than to connect: an idle connection whose server vanished
    /// must not hold who asked for one.
    pub fn ping(self: *Connection) !void {
        self.transport.patience(self.timeouts.connect_ms);
        defer self.transport.patience(self.timeouts.response_ms);
        try self.exec("select 1", &.{});
    }

    pub fn close(self: *Connection) void {
        logger.verbose(module_name, "conn closing", .{});
        if (!self.broken) self.terminate() catch {};
        self.transport.close(self.io);
        self.gpa.destroy(self);
        logger.debug(module_name, "connection closed", .{});
    }

    pub fn lastMessage(self: *const Connection) []const u8 {
        return self.message_buffer[0..self.message_len];
    }

    /// The SQLSTATE of the last error the server sent: what kind of error it was.
    pub fn lastCode(self: *const Connection) []const u8 {
        return self.code_buffer[0..self.code_len];
    }

    /// The rows must be read to the end, or `finish`ed, before the next query.
    pub fn query(self: *Connection, sql: []const u8, params: []const Param) !Rows {
        const started: clock.Stopwatch = .start();
        self.send(sql, params) catch return self.lost();
        return .{ .connection = self, .started = started };
    }

    pub fn exec(self: *Connection, sql: []const u8, params: []const Param) !void {
        var rows = try self.query(sql, params);
        while (try rows.next()) |_| {}
    }

    /// Runs `sql` with the simple query: one or more statements, with no parameters, whose rows are dropped (the script
    /// of a migration). The first error stops it; outside `begin`, the server undoes what it had done of it.
    pub fn script(self: *Connection, sql: []const u8) !void {
        if (std.mem.indexOfScalar(u8, sql, 0) != null) return Error.Protocol;
        const started: clock.Stopwatch = .start();
        self.sendScript(sql) catch return self.lost();
        try self.settle();
        started.verbose(module_name, "script ({d} bytes)", .{sql.len});
    }

    fn sendScript(self: *Connection, sql: []const u8) !void {
        if (self.broken) return Error.ConnectionLost;
        statement_log.sent(sql, &.{});
        const w = &self.transport.writer.interface;
        try header(w, 'Q', sql.len + 1);
        try w.writeAll(sql);
        try w.writeByte(0);
        try w.flush();
    }

    /// Reads up to `ReadyForQuery` past an error, which the simple query sends before it: the error is answered after.
    fn settle(self: *Connection) !void {
        var failure: ?Error = null;
        while (true) {
            const message = try self.receive();
            switch (message.tag) {
                'Z' => {
                    self.ready(message.body);
                    if (failure) |found| return found;
                    return;
                },
                'E' => failure = self.refused(message.body),
                else => {},
            }
        }
    }

    /// On a broken connection nothing goes out: its answer would be waited for in vain, or be of an older query.
    fn send(self: *Connection, sql: []const u8, params: []const Param) !void {
        if (self.broken) return Error.ConnectionLost;
        statement_log.sent(sql, params);
        const w = &self.transport.writer.interface;
        try header(w, 'P', 1 + sql.len + 1 + 2);
        try w.writeByte(0);
        try w.writeAll(sql);
        try w.writeByte(0);
        try w.writeInt(u16, 0, .big);
        try bind(w, params);
        try header(w, 'E', 1 + 4);
        try w.writeByte(0);
        try w.writeInt(u32, 0, .big);
        try header(w, 'S', 0);
        try w.flush();
    }

    fn startup(self: *Connection, options: Options) !void {
        logger.verbose(module_name, "conn starting", .{});
        var buffer: [1024]u8 = undefined;
        var body = std.Io.Writer.fixed(&buffer);
        try body.writeInt(u32, protocol_version, .big);
        try body.print("user\x00{s}\x00database\x00{s}\x00", .{ options.user, options.database });
        try body.print("client_encoding\x00UTF8\x00DateStyle\x00ISO\x00search_path\x00\"{s}\"\x00", .{options.schema});
        try body.print("statement_timeout\x00{d}\x00", .{options.timeouts.statement_ms});
        try body.print("idle_in_transaction_session_timeout\x00{d}\x00", .{options.timeouts.idle_transaction_ms});
        try body.writeAll(watched ++ "\x00");
        const w = &self.transport.writer.interface;
        try w.writeInt(u32, @intCast(body.end + 4), .big);
        try w.writeAll(body.buffered());
        try w.flush();
    }

    fn authenticate(self: *Connection, options: Options) !void {
        logger.verbose(module_name, "conn authentication", .{});
        var random: [18]u8 = undefined;
        self.io.random(&random);
        var client = scram.Client.init(random);
        var proof: Proof = .none;
        while (true) {
            const message = try self.receive();
            if (message.tag == 'E') return self.unauthorized(message.body);
            if (message.tag != 'R' or message.body.len < 4) return Error.Protocol;
            const data = message.body[4..];
            const step = std.mem.readInt(u32, message.body[0..4], .big);
            proof = proof.after(step) orelse return Error.AuthenticationFailed;
            switch (step) {
                0 => return,
                3 => {
                    // There is no TLS here: across a network anyone on the way would read it.
                    if (!onThisMachine(options.host)) return Error.UnsupportedAuthentication;
                    try self.sendPassword(options.password);
                    self.password_checked = true;
                },
                10 => try self.sendSaslInitial(client.first()),
                11 => try self.sendRaw(try client.final(options.password, data)),
                12 => {
                    try client.verify(data);
                    self.password_checked = true;
                },
                else => return Error.UnsupportedAuthentication,
            }
        }
    }

    /// An error before the session: the user or the password not taken, or another error of the server.
    fn unauthorized(self: *Connection, body: []const u8) Error {
        const failure = self.refused(body);
        const code = self.lastCode();
        if (std.mem.eql(u8, code, "28P01") or std.mem.eql(u8, code, "28000")) return Error.AuthenticationFailed;
        return failure;
    }

    fn sendPassword(self: *Connection, password: []const u8) !void {
        const w = &self.transport.writer.interface;
        try header(w, 'p', password.len + 1);
        try w.writeAll(password);
        try w.writeByte(0);
        try w.flush();
    }

    fn sendSaslInitial(self: *Connection, first: []const u8) !void {
        const w = &self.transport.writer.interface;
        try header(w, 'p', scram.mechanism.len + 1 + 4 + first.len);
        try w.writeAll(scram.mechanism ++ "\x00");
        try w.writeInt(u32, @intCast(first.len), .big);
        try w.writeAll(first);
        try w.flush();
    }

    fn sendRaw(self: *Connection, data: []const u8) !void {
        const w = &self.transport.writer.interface;
        try header(w, 'p', data.len);
        try w.writeAll(data);
        try w.flush();
    }

    fn terminate(self: *Connection) !void {
        logger.verbose(module_name, "conn terminating", .{});
        try header(&self.transport.writer.interface, 'X', 0);
        try self.transport.writer.interface.flush();
    }

    fn receive(self: *Connection) !Message {
        const r = &self.transport.reader.interface;
        const head = r.takeArray(5) catch return self.lost();
        const length = std.mem.readInt(u32, head[1..5], .big);
        const tag = head[0];
        if (length < 4 or length - 4 > self.read_buffer.len) {
            self.broken = true;
            return Error.Protocol;
        }
        const body = r.take(length - 4) catch return self.lost();
        return .{ .tag = tag, .body = body };
    }

    /// Reads up to `ReadyForQuery`.
    fn drain(self: *Connection) !void {
        while (true) {
            const message = try self.receive();
            if (message.tag == 'Z') return self.ready(message.body);
            if (message.tag == 'E') return self.refused(message.body);
        }
    }

    fn ready(self: *Connection, body: []const u8) void {
        if (body.len > 0) self.status = body[0];
    }

    /// Keeps the text of an `ErrorResponse`.
    fn refused(self: *Connection, body: []const u8) Error {
        self.code_len = 0;
        var fields = std.mem.splitScalar(u8, body, 0);
        while (fields.next()) |field| {
            if (field.len == 0) continue;
            switch (field[0]) {
                'M' => {
                    self.message_len = @min(field.len - 1, self.message_buffer.len);
                    @memcpy(self.message_buffer[0..self.message_len], field[1..][0..self.message_len]);
                },
                'C' => {
                    self.code_len = @min(field.len - 1, self.code_buffer.len);
                    @memcpy(self.code_buffer[0..self.code_len], field[1..][0..self.code_len]);
                },
                else => {},
            }
        }
        return Error.Postgres;
    }

    fn lost(self: *Connection) Error {
        self.broken = true;
        return Error.ConnectionLost;
    }
};

/// The rows of a query, read from the server as `next` asks for them.
pub const Rows = struct {
    connection: *Connection,
    done: bool = false,
    /// When the query was sent, for the timing log.
    started: clock.Stopwatch,

    pub fn next(self: *Rows) !?Row {
        while (!self.done) {
            const message = try self.connection.receive();
            switch (message.tag) {
                'D' => return .{ .data = message.body },
                'Z' => {
                    self.connection.ready(message.body);
                    self.done = true;
                    self.logElapsed();
                },
                'E' => return self.fail(message.body),
                else => {},
            }
        }
        return null;
    }

    /// Drops what is left; the error among it, which may undo what the statement did (a constraint checked at its end), is
    /// answered. For who read the rows it wanted of a statement that writes.
    pub fn end(self: *Rows) !void {
        while (try self.next()) |_| {}
    }

    /// Drops what is left, an error included: for a `defer`, when what matters was read or already failed.
    pub fn finish(self: *Rows) void {
        while (self.next() catch null) |_| {}
    }

    fn logElapsed(self: *const Rows) void {
        self.started.trace(module_name, "query", .{});
    }

    fn fail(self: *Rows, body: []const u8) anyerror {
        const failure = self.connection.refused(body);
        self.done = true;
        try self.connection.drain();
        return failure;
    }
};

/// A row in the read buffer: it, and the values taken from it, live until the next call on the connection.
pub const Row = struct {
    /// The body of a `DataRow`: the column count, then each value after its length.
    data: []const u8,

    pub fn get(self: Row, column: usize) ?[]const u8 {
        var at: usize = 2;
        var index: usize = 0;
        while (at + 4 <= self.data.len) : (index += 1) {
            const length = std.mem.readInt(i32, self.data[at..][0..4], .big);
            at += 4;
            if (index == column) return if (length < 0) null else self.data[at..][0..@intCast(length)];
            if (length > 0) at += @intCast(length);
        }
        return null;
    }

    pub fn text(self: Row, column: usize) []const u8 {
        return self.get(column) orelse "";
    }
};

/// Whether `host` is this machine, by its loopback address.
pub fn onThisMachine(host: []const u8) bool {
    if (std.mem.eql(u8, host, "localhost")) return true;
    const address = net.IpAddress.parse(host, 0) catch return false;
    return switch (address) {
        .ip4 => |ip4| ip4.bytes[0] == 127,
        .ip6 => |ip6| std.mem.eql(u8, &ip6.bytes, &(@as([15]u8, @splat(0)) ++ .{1})),
    };
}

// coverage: off
fn connect(io: std.Io, host: []const u8, port: u16) !net.Stream {
    const name = if (std.mem.eql(u8, host, "localhost")) "127.0.0.1" else host;
    if (net.IpAddress.parse(name, port)) |address| {
        return address.connect(io, .{ .mode = .stream });
    } else |_| {
        const host_name = try net.HostName.init(name);
        return host_name.connect(io, port, .{ .mode = .stream });
    }
}

/// Tag and length of a message whose body has `size` bytes.
fn header(w: *std.Io.Writer, tag: u8, size: usize) !void {
    try w.writeByte(tag);
    try w.writeInt(u32, @intCast(size + 4), .big);
}

fn bind(w: *std.Io.Writer, params: []const Param) !void {
    var size: usize = 1 + 1 + 2 + 2 + 2;
    for (params) |param| size += 4 + if (param) |value| value.len else 0;
    try header(w, 'B', size);
    try w.writeAll("\x00\x00");
    try w.writeInt(u16, 0, .big);
    try w.writeInt(u16, @intCast(params.len), .big);
    for (params) |param| {
        const value = param orelse {
            try w.writeInt(i32, -1, .big);
            continue;
        };
        try w.writeInt(i32, @intCast(value.len), .big);
        try w.writeAll(value);
    }
    try w.writeInt(u16, 0, .big);
}
