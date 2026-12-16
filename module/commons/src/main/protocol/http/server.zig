//! The HTTP/1.1 server over `std.Io.net`: one thread accepts and queues the connections, an elastic pool of worker threads
//! serves them, each through a chain of filters and then the handler.
//! No routes, JSON or error format: that belongs to the layers above.
const module_name: []const u8 = "protocol.http";
const logger = @import("logger.zig");

const std = @import("std");
const message = @import("protocol/http/message.zig");
const parser = @import("protocol/http/parser.zig");
const status_mod = @import("protocol/http/status.zig");
const workers_mod = @import("protocol/http/workers.zig");
const Workers = workers_mod.Workers;

const Allocator = std.mem.Allocator;
const net = std.Io.net;

/// The end of the chain. `context` is yours; return an error and `Config.on_failure` answers.
pub const Handler = struct {
    context: ?*anyopaque = null,
    call: *const fn (context: ?*anyopaque, arena: Allocator, request: *message.Request) anyerror!message.Response,
};

/// A link: decides whether to call `next.run`, and may change the request or the response around it.
pub const Filter = struct {
    context: ?*anyopaque = null,
    call: *const fn (context: ?*anyopaque, arena: Allocator, request: *message.Request, next: Next) anyerror!message.Response,
};

pub const Next = struct {
    filters: []const Filter,
    handler: Handler,

    pub fn run(self: Next, arena: Allocator, request: *message.Request) anyerror!message.Response {
        if (self.filters.len == 0) return self.handler.call(self.handler.context, arena, request);
        const head = self.filters[0];
        return head.call(head.context, arena, request, .{ .filters = self.filters[1..], .handler = self.handler });
    }
};

pub const Config = struct {
    handler: Handler,
    filters: []const Filter = &.{},
    limits: parser.Limits = .{},
    /// The threads serving connections.
    pool: workers_mod.Limits = .{},
    /// A connection silent between requests for this long is closed, freeing its worker; 0 is no limit.
    keep_alive_timeout_ms: u32 = 30_000,
    /// Answer for a handler or filter that failed; the default is 500 without a body (never leak the error).
    on_failure: *const fn (err: anyerror) message.Response = internalError,
};

fn internalError(_: anyerror) message.Response {
    return message.Response.init(.internal_server_error, "");
}

pub const Server = struct {
    gpa: Allocator,
    io: std.Io,
    config: Config,
    listener: ?net.Server = null,
    hands: ?Workers = null,
    group: std.Io.Group = .init,
    port_number: u16 = 0,

    pub fn init(gpa: Allocator, io: std.Io, config: Config) Server {
        logger.trace(module_name, "server initializing", .{});
        return .{ .gpa = gpa, .io = io, .config = config };
    }

    /// Listens on loopback; `0` picks a free port (read it with `port`). Connections are served in the background;
    /// the server must not move until `stop`.
    // unwraps: 2
    pub fn start(self: *Server, port_request: u16) !void {
        logger.trace(module_name, "server starting on port {d}", .{port_request});
        try self.open(port_request);
        errdefer self.stop();
        const hands = &self.hands.?;
        try hands.prestart();
        try self.group.concurrent(self.io, acceptLoop, .{ self, self.listener.?, hands });
    }

    pub fn port(self: *const Server) u16 {
        return self.port_number;
    }

    /// Stops accepting, hangs up the connections in flight, joins the threads and closes the socket.
    pub fn stop(self: *Server) void {
        logger.trace(module_name, "server stopping", .{});
        if (self.hands) |*hands| hands.halt();
        self.group.cancel(self.io);
        if (self.hands) |*hands| hands.deinit();
        self.hands = null;
        if (self.listener) |*listener| listener.deinit(self.io);
        self.listener = null;
    }

    /// Blocks while the server runs.
    // coverage: off
    pub fn wait(self: *Server) void {
        self.group.await(self.io) catch {};
    }

    fn open(self: *Server, port_request: u16) !void {
        const address: net.IpAddress = .{ .ip4 = .loopback(port_request) };
        var listener = try address.listen(self.io, .{ .reuse_address = true });
        errdefer listener.deinit(self.io);
        self.hands = try Workers.init(self.gpa, self.io, .{ .context = self, .serve = serve }, self.config.pool);
        self.port_number = listener.socket.address.getPort();
        self.listener = listener;
    }

    /// One request from `reader` to one response on `out`; false when the connection must close.
    pub fn exchange(self: *Server, arena: Allocator, reader: *std.Io.Reader, out: *std.Io.Writer) !bool {
        const writer = @import("protocol/http/writer.zig");
        var request = parser.readRequest(arena, reader, self.config.limits) catch |err| {
            const status = parser.statusOf(err) orelse return false;
            try writer.writeResponse(out, &message.Response.init(status, ""), false, false);
            return false;
        };

        const uuid = @import("uuid.zig");
        request.id = try uuid.v4(arena, self.io);
        var response = self.chain(arena, &request);
        try response.header(arena, "x-request-id", request.id);
        const keep = keepAlive(&request);
        try writer.writeResponse(out, &response, keep, request.method.headOnly());
        return keep;
    }

    fn chain(self: *Server, arena: Allocator, request: *message.Request) message.Response {
        const next: Next = .{ .filters = self.config.filters, .handler = self.config.handler };
        return next.run(arena, request) catch |err| self.config.on_failure(err);
    }

    /// Serves requests from `reader` until one asks to close, the peer goes away or a write fails.
    pub fn connection(self: *Server, reader: *std.Io.Reader, out: *std.Io.Writer) void {
        self.requests(reader, out, null);
    }

    /// `connection` that, given the `socket` under `reader`, gives up on one silent for `keep_alive_timeout_ms`.
    fn requests(self: *Server, reader: *std.Io.Reader, out: *std.Io.Writer, socket: ?net.Socket.Handle) void {
        while (true) {
            if (socket) |handle| {
                if (reader.bufferedLen() == 0 and !readable(handle, self.config.keep_alive_timeout_ms)) return;
            }
            var arena = std.heap.ArenaAllocator.init(self.gpa);
            defer arena.deinit();
            const again = self.exchange(arena.allocator(), reader, out) catch return;
            if (!again) return;
        }
    }
};

fn keepAlive(request: *const message.Request) bool {
    const value = request.header("connection") orelse return true;
    return !std.ascii.eqlIgnoreCase(value, "close");
}

/// Whether the socket has something to read (or was hung up) before `timeout_ms`.
// coverage: off
fn readable(handle: net.Socket.Handle, timeout_ms: u32) bool {
    var fds = [_]std.posix.pollfd{.{ .fd = handle, .events = std.posix.POLL.IN, .revents = 0 }};
    const limit: i32 = if (timeout_ms == 0) -1 else std.math.cast(i32, timeout_ms) orelse std.math.maxInt(i32);
    const ready = std.posix.poll(&fds, limit) catch return false;
    return ready > 0;
}

fn acceptLoop(self: *Server, listener_value: net.Server, hands: *Workers) std.Io.Cancelable!void {
    var listener = listener_value;
    while (true) {
        const stream = listener.accept(self.io) catch |err| {
            try keepAccepting(err);
            continue;
        };
        if (!hands.push(stream)) stream.close(self.io);
    }
}

/// Only a cancellation ends the accept loop; any other failure (descriptors exhausted, an aborted peer) is retried.
pub fn keepAccepting(err: net.Server.AcceptError) std.Io.Cancelable!void {
    return switch (err) {
        error.Canceled => error.Canceled,
        else => {},
    };
}

fn serve(context: *anyopaque, stream: net.Stream) void {
    const self: *Server = @ptrCast(@alignCast(context));
    var in_buffer: [8192]u8 = undefined;
    var out_buffer: [4096]u8 = undefined;
    var reader = stream.reader(self.io, &in_buffer);
    var out = stream.writer(self.io, &out_buffer);
    self.requests(&reader.interface, &out.interface, stream.socket.handle);
}
