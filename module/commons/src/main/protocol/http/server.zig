//! The HTTP/1.1 server over `std.Io.net`: one task per connection, a chain of filters, then the handler.
//! No routes, JSON or error format: that belongs to the layers above.

const std = @import("std");
const message = @import("protocol/http/message.zig");
const parser = @import("protocol/http/parser.zig");
const status_mod = @import("protocol/http/status.zig");
const writer = @import("protocol/http/writer.zig");
const uuid = @import("uuid.zig");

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
    group: std.Io.Group = .init,
    port_number: u16 = 0,

    pub fn init(gpa: Allocator, io: std.Io, config: Config) Server {
        return .{ .gpa = gpa, .io = io, .config = config };
    }

    /// Listens on loopback; `0` picks a free port (read it with `port`). Connections are served in the background.
    pub fn start(self: *Server, port_request: u16) !void {
        const address: net.IpAddress = .{ .ip4 = .loopback(port_request) };
        var listener = try address.listen(self.io, .{ .reuse_address = true });
        errdefer listener.deinit(self.io);
        self.port_number = listener.socket.address.getPort();
        self.listener = listener;
        try self.group.concurrent(self.io, acceptLoop, .{ self, listener });
    }

    pub fn port(self: *const Server) u16 {
        return self.port_number;
    }

    /// Stops accepting, cancels the connections in flight and closes the socket.
    pub fn stop(self: *Server) void {
        self.group.cancel(self.io);
        if (self.listener) |*listener| listener.deinit(self.io);
        self.listener = null;
    }

    /// One request from `reader` to one response on `out`; false when the connection must close.
    pub fn exchange(self: *Server, arena: Allocator, reader: *std.Io.Reader, out: *std.Io.Writer) !bool {
        var request = parser.readRequest(arena, reader, self.config.limits) catch |err| {
            const status = parser.statusOf(err) orelse return false;
            try writer.writeResponse(out, &message.Response.init(status, ""), false, false);
            return false;
        };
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
        while (true) {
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

fn acceptLoop(self: *Server, listener_value: net.Server) std.Io.Cancelable!void {
    var listener = listener_value;
    while (true) {
        const stream = listener.accept(self.io) catch |err| {
            try keepAccepting(err);
            continue;
        };
        self.group.async(self.io, serve, .{ self, stream });
    }
}

/// Only a cancellation ends the accept loop; any other failure (descriptors exhausted, an aborted peer) is retried.
pub fn keepAccepting(err: net.Server.AcceptError) std.Io.Cancelable!void {
    return switch (err) {
        error.Canceled => error.Canceled,
        else => {},
    };
}

fn serve(self: *Server, stream: net.Stream) void {
    defer stream.close(self.io);
    var in_buffer: [8192]u8 = undefined;
    var out_buffer: [4096]u8 = undefined;
    var reader = stream.reader(self.io, &in_buffer);
    var out = stream.writer(self.io, &out_buffer);
    self.connection(&reader.interface, &out.interface);
}
