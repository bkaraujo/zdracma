//! The HTTP/1.1 server, with no thread of its own: the listener and every connection waiting for its next request are
//! parked in the `Reactor`, and a thread of the shared `ThreadPool` is taken only to accept, and to read and answer a
//! request that has started to arrive. Each request goes through a chain of filters and then the handler, in the
//! `Fiber` of its connection: a wait for the client or the database parks it and gives the thread to other requests.
//! A connection that opens with the preface of HTTP/2 (prior knowledge, as a proxy that ends TLS speaks to its backend)
//! is served by `protocol/http2/session.zig`, through the same filters and handler; any other speaks HTTP/1.1.
//! The buffers of the connections come from an `ObjectPool`, trimmed when idle.
//! No routes, JSON or error format: that belongs to the layers above.
const std = @import("std");
const Allocator = std.mem.Allocator;
const linux = std.os.linux;
const net = std.Io.net;

const Fiber = @import("concurrency/fiber.zig").Fiber;
const object_pool = @import("concurrency/object_pool.zig");
const Periodic = @import("concurrency/periodic.zig").Periodic;
const reactor_module = @import("concurrency/reactor.zig");
const Reactor = reactor_module.Reactor;
const Task = reactor_module.Task;
const Wait = reactor_module.Wait;
const logger = @import("logger.zig");
const message = @import("protocol/http/message.zig");
const Pace = @import("protocol/http/pace.zig").Pace;
const parser = @import("protocol/http/parser.zig");
const Socket = @import("protocol/http/socket.zig").Socket;
const sessions = @import("protocol/http2/session.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.protocol.http";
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

/// What is left of the chain after a filter: the filters that follow it, then the handler.
pub const Next = struct {
    filters: []const Filter,
    handler: Handler,

    pub fn run(self: Next, arena: Allocator, request: *message.Request) anyerror!message.Response {
        if (self.filters.len == 0) return self.handler.call(self.handler.context, arena, request);
        const head = self.filters[0];
        return head.call(head.context, arena, request, .{ .filters = self.filters[1..], .handler = self.handler });
    }
};

/// What the server runs and its limits. The slices and contexts are the caller's and must outlive the server.
pub const Config = struct {
    handler: Handler,
    /// The IP the server listens on, IPv4 or IPv6, as a literal: loopback by default; `0.0.0.0` (or `::`) takes every
    /// interface, as in a container.
    address: []const u8 = "127.0.0.1",
    filters: []const Filter = &.{},
    limits: parser.Limits = .{},
    /// Connections open at once; more wait in the system's queue until one closes.
    max_connections: u16 = 256,
    /// A connection silent between requests for this long is closed; 0 is no limit.
    keep_alive_timeout_ms: u32 = 30_000,
    /// Longest wait for the next bytes of a request that has started, or for the client to take the response;
    /// 0 is no limit.
    request_timeout_ms: u32 = 30_000,
    /// How long a request may take to arrive as a whole, however little is waited for each piece; a body gives it more time
    /// as it comes (`pace.zig`). 0 is no limit.
    arrival_timeout_ms: u32 = 60_000,
    /// Streams of one HTTP/2 connection open at once.
    max_streams: u32 = 100,
    /// Bytes the HTTP/2 streams of every connection may hold together (`sessions.Config.max_total_memory`).
    max_stream_memory: usize = 256 * 1024 * 1024,
    /// How often `stop` warns while connections are still being served.
    report_ms: u32 = 5000,
    /// Answer for a handler or filter that failed; the default is 500 without a body (never leak the error).
    on_failure: *const fn (err: anyerror) message.Response = internalError,
};

fn internalError(_: anyerror) message.Response {
    return message.Response.init(.internal_server_error, "");
}

/// One accepted connection, with its buffers; reused for the next one.
const Connection = struct {
    server: *Server,
    index: u32,
    handle: linux.fd_t,
    wait: Wait,
    socket: Socket,
    /// Until its first bytes say which protocol the connection speaks.
    protocol: enum { unknown, http1, http2 },
    /// The state of HTTP/2, while the connection speaks it.
    session: ?*sessions.Session,
    in: [8192]u8,
    out: [4096]u8,
    /// Where its requests are answered; kept, with its stack, while the connection's buffers are.
    fiber: Fiber,
    /// Whether the connection stays open once the fiber has answered what had arrived.
    alive: bool,
    /// It left requests or frames in its buffer to give the thread to others: it goes on in `turn_ms`.
    unfinished: bool,
};

/// The buffers of the connections, at most `Config.max_connections`; a lease lasts while its connection is open.
const Connections = object_pool.ObjectPool(Connection);

/// Pause before accepting again when every connection is in use or the system refused one.
const retry_ms = 10;
/// Connections accepted in a row before the listener waits its turn again.
const accept_batch = 64;
/// Requests, or frames of HTTP/2, a connection may have served in a row before the other connections take the thread.
const turn = 64;
/// How long a connection that used its turn waits for the next one.
const turn_ms = 1;
/// Buffers left unused this long are freed.
const buffers_idle_ms = 60_000;
/// Stack of the fiber of each connection: handlers, filters and the database driver run on it. Only the pages a request
/// touches take memory.
pub const fiber_stack_kb = 512;

/// One listener and its connections. The reactor and the connections keep pointers to it while it runs.
pub const Server = struct {
    gpa: Allocator,
    io: std.Io,
    config: Config,
    reactor: *Reactor = undefined,
    /// Set while the server runs; the fields below it are valid only then.
    listener: ?net.Server = null,
    listen_handle: linux.fd_t = -1,
    connections: Connections = undefined,
    /// The connection of each lease, for `stop` to wake those parked.
    open_connections: []std.atomic.Value(?*Connection) = &.{},
    upkeep: Periodic = undefined,
    accepting: Wait = .{ .task = .{ .run = acceptTask } },
    /// The accept loop, each open connection and each thread parking one; `stop` waits for 0.
    live: std.atomic.Value(u32) = .init(0),
    stopping: std.atomic.Value(bool) = .init(false),
    saturated: std.atomic.Value(bool) = .init(false),
    /// What the HTTP/2 streams of all connections hold.
    stream_bytes: std.atomic.Value(usize) = .init(0),
    /// The system refused the last connection: said in the log once, not at each try. Only the accept loop touches it.
    refusing: bool = false,
    port_number: u16 = 0,

    pub fn init(gpa: Allocator, io: std.Io, config: Config) Server {
        logger.debug(module_name, "server initializing", .{});
        return .{ .gpa = gpa, .io = io, .config = config };
    }

    /// Listens on `config.address`; `0` picks a free port (read it with `port`). Connections are served by the threads of the
    /// reactor's pool; the server must not move until `stop`.
    pub fn start(self: *Server, port_request: u16, reactor: *Reactor) !void {
        logger.trace(module_name, "server starting on port {d}", .{port_request});
        self.reactor = reactor;
        self.stopping.store(false, .seq_cst);
        try self.listen(port_request);
        errdefer self.stop();
        try self.upkeep.start();
        self.live.store(1, .seq_cst);
        errdefer self.live.store(0, .seq_cst);
        try reactor.park(&self.accepting, self.listen_handle, 0);
        logger.debug(module_name, "server started on port {d}", .{self.port_number});
    }

    pub fn port(self: *const Server) u16 {
        return self.port_number;
    }

    /// Stops accepting, closes the connections waiting for a request, waits for those being served and closes the
    /// socket.
    pub fn stop(self: *Server) void {
        var listener = self.listener orelse return;
        logger.debug(module_name, "server stopping ({d} connections)", .{self.connections.size() -| self.connections.idleCount()});
        self.upkeep.stop();
        self.stopping.store(true, .seq_cst);
        _ = self.reactor.cancel(&self.accepting);
        for (self.open_connections) |*entry| {
            if (entry.load(.acquire)) |parked| _ = self.reactor.cancel(&parked.wait);
        }
        self.settle();
        self.connections.deinit();
        self.gpa.free(self.open_connections);
        self.open_connections = &.{};
        listener.deinit(self.io);
        self.listener = null;
        logger.debug(module_name, "server stopped", .{});
    }

    fn listen(self: *Server, port_request: u16) !void {
        const address = try net.IpAddress.parse(self.config.address, port_request);
        var listener = try address.listen(self.io, .{ .reuse_address = true });
        errdefer listener.deinit(self.io);
        try nonBlocking(listener.socket.handle);
        const most: u32 = @max(self.config.max_connections, 1);
        const open_connections = try self.gpa.alloc(std.atomic.Value(?*Connection), most);
        errdefer self.gpa.free(open_connections);
        @memset(open_connections, .init(null));
        self.connections = try Connections.init(self.gpa, self.io, "http", self.factory(), .{
            .max_size = most,
            .validate_on_acquire = false,
            .idle_timeout_ms = buffers_idle_ms,
            .max_lifetime_ms = 0,
            .lease_timeout_ms = 0,
        });
        self.open_connections = open_connections;
        self.upkeep = Periodic.init(self.reactor, self.io, 1000, .{ .context = &self.connections, .run = Connections.lookAfter });
        self.listen_handle = listener.socket.handle;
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

        const response = try self.respond(arena, &request);
        const keep = keepAlive(&request);
        try writer.writeResponse(out, &response, keep, request.method.headOnly());
        return keep;
    }

    /// The id of the request, the chain, and the id in the response.
    fn respond(self: *Server, arena: Allocator, request: *message.Request) !message.Response {
        const uuid = @import("uuid.zig");

        request.id = try uuid.v4(arena, self.io);
        var response = self.chain(arena, request);
        try response.header(arena, "x-request-id", request.id);
        return response;
    }

    /// `respond` for a stream of HTTP/2; a failure of its own (no memory in the arena) is answered as a failing handler is.
    // coverage: off
    fn respondStream(context: ?*anyopaque, arena: Allocator, request: *message.Request) message.Response {
        const self: *Server = @ptrCast(@alignCast(context));
        return self.respond(arena, request) catch |err| self.config.on_failure(err);
    }

    fn chain(self: *Server, arena: Allocator, request: *message.Request) message.Response {
        const next: Next = .{ .filters = self.config.filters, .handler = self.config.handler };
        return next.run(arena, request) catch |err| self.config.on_failure(err);
    }

    /// Serves requests from `reader` until one asks to close, the peer goes away or a write fails.
    pub fn connection(self: *Server, reader: *std.Io.Reader, out: *std.Io.Writer) void {
        while (self.answer(reader, out)) {}
    }

    /// Answers the requests already arriving; false when the connection must close.
    fn serveSome(self: *Server, served: *Connection) bool {
        if (served.protocol == .unknown) served.protocol = self.detect(served) orelse return false;
        if (served.session) |session| return self.serveFrames(session, served);
        for (0..turn) |_| {
            served.socket.pace = .start(self.config.arrival_timeout_ms);
            if (!self.answer(&served.socket.reader, &served.socket.writer)) return false;
            if (served.socket.reader.bufferedLen() == 0) return true;
        }
        served.unfinished = true;
        return true;
    }

    /// HTTP/2 when the first bytes are its preface, and the session opened; null when the connection must close.
    fn detect(self: *Server, served: *Connection) ?@FieldType(Connection, "protocol") {
        const reader = &served.socket.reader;
        served.socket.pace = .start(self.config.arrival_timeout_ms);

        const frame = @import("protocol/http2/frame.zig");
        while (true) {
            const seen = reader.buffered();
            const length = @min(seen.len, frame.preface.len);
            if (!std.mem.eql(u8, seen[0..length], frame.preface[0..length])) return .http1;
            if (length == frame.preface.len) break;
            reader.fillMore() catch return null;
        }
        reader.toss(frame.preface.len);
        return self.openSession(served);
    }

    /// The session of a connection of HTTP/2, its SETTINGS written; null without memory, or when they cannot be written.
    // coverage: off
    fn openSession(self: *Server, served: *Connection) ?@FieldType(Connection, "protocol") {
        const out = &served.socket.writer;
        const session = self.gpa.create(sessions.Session) catch return null;
        const config: sessions.Config = .{
            .limits = self.config.limits,
            .max_concurrent_streams = self.config.max_streams,
            .arrival_ms = self.config.arrival_timeout_ms,
            .drain_ms = self.config.arrival_timeout_ms,
            .total = &self.stream_bytes,
            .max_total_memory = self.config.max_stream_memory,
        };
        session.* = .init(self.gpa, config, .{ .context = self, .call = respondStream });
        session.open(out) catch {
            session.deinit();
            self.gpa.destroy(session);
            return null;
        };
        served.session = session;
        return .http2;
    }

    fn serveFrames(self: *Server, session: *sessions.Session, served: *Connection) bool {
        for (0..turn) |_| {
            served.socket.pace = .start(self.config.arrival_timeout_ms);
            if (!session.step(&served.socket.reader, &served.socket.writer)) return false;
            if (served.socket.reader.bufferedLen() == 0) return true;
        }
        served.unfinished = true;
        return true;
    }

    /// One exchange in its own arena; false when the connection must close.
    fn answer(self: *Server, reader: *std.Io.Reader, out: *std.Io.Writer) bool {
        var arena = std.heap.ArenaAllocator.init(self.gpa);
        defer arena.deinit();
        return self.exchange(arena.allocator(), reader, out) catch false;
    }

    fn acceptTask(task: *Task) void {
        const wait: *Wait = @fieldParentPtr("task", task);
        const self: *Server = @alignCast(@fieldParentPtr("accepting", wait));
        if (wait.outcome == .canceled or self.stopping.load(.seq_cst)) return self.leave();
        const pause = self.acceptSome();
        const handle: ?linux.fd_t = if (pause == 0) self.listen_handle else null;
        self.repark(wait, handle, pause) catch |err| {
            logger.warn(module_name, "server no longer accepting connections: {t}", .{err});
            self.leave();
        };
    }

    /// Accepts what is waiting, up to `accept_batch`; 0 to wait for the listener again, or milliseconds to pause.
    fn acceptSome(self: *Server) u32 {
        for (0..accept_batch) |_| {
            const lease = self.lend() orelse return self.saturate();
            const result = linux.accept4(self.listen_handle, null, null, linux.SOCK.CLOEXEC);
            switch (linux.errno(result)) {
                .SUCCESS => {
                    self.refusing = false;
                    self.open(lease, @intCast(result));
                },
                .AGAIN => {
                    self.connections.release(lease);
                    return 0;
                },
                else => |err| {
                    self.connections.release(lease);
                    if (!self.refusing) logger.warn(module_name, "cannot accept connections: {t}", .{err});
                    self.refusing = true;
                    return retry_ms;
                },
            }
        }
        return 0;
    }

    fn saturate(self: *Server) u32 {
        if (!self.saturated.swap(true, .monotonic)) {
            logger.warn(module_name, "all {d} connections in use; new ones wait", .{self.open_connections.len});
        }
        return retry_ms;
    }

    fn open(self: *Server, lease: Connections.Lease, handle: linux.fd_t) void {
        if (self.saturated.load(.monotonic)) self.saturated.store(false, .monotonic);
        undelayed(handle);
        const accepted = lease.object;
        accepted.server = self;
        accepted.index = lease.index;
        accepted.handle = handle;
        accepted.wait = .{ .task = .{ .run = serveTask } };
        accepted.protocol = .unknown;
        accepted.session = null;
        accepted.unfinished = false;
        accepted.socket.init(handle, self.config.request_timeout_ms, &accepted.in, &accepted.out);
        self.enter();
        self.open_connections[lease.index].store(accepted, .release);
        logger.debug(module_name, "connection opened", .{});
        self.park(accepted);
    }

    fn serveTask(task: *Task) void {
        const wait: *Wait = @fieldParentPtr("task", task);
        const open_connection: *Connection = @fieldParentPtr("wait", wait);
        const self = open_connection.server;
        const resumed = open_connection.unfinished and wait.outcome == .timeout;
        open_connection.unfinished = false;
        if (wait.outcome == .timeout and !resumed) {
            logger.trace(module_name, "closing a connection idle for {d} ms", .{self.config.keep_alive_timeout_ms});
        }
        if ((wait.outcome != .ready and !resumed) or self.stopping.load(.seq_cst)) {
            // Outside its fiber a wait would hold the thread: a client that takes nothing more is not told.
            open_connection.socket.link.patient = false;
            if (open_connection.session) |session| session.goAway(&open_connection.socket.writer);
            return self.hangUp(open_connection);
        }
        open_connection.fiber.reset();
        open_connection.fiber.run();
    }

    /// The body of a connection's fiber: what has arrived, answered.
    fn serveFiber(fiber: *Fiber) void {
        const open_connection: *Connection = @fieldParentPtr("fiber", fiber);
        open_connection.alive = open_connection.server.serveSome(open_connection);
    }

    /// Once the fiber has answered, on the thread it ended on: the connection waits for its next request, or closes.
    fn answered(fiber: *Fiber) void {
        const open_connection: *Connection = @fieldParentPtr("fiber", fiber);
        const self = open_connection.server;
        if (!open_connection.alive) return self.hangUp(open_connection);
        self.park(open_connection);
    }

    /// Leaves the connection in the reactor until its next request starts to arrive.
    fn park(self: *Server, open_connection: *Connection) void {
        const more = open_connection.unfinished;
        const handle: ?linux.fd_t = if (more) null else open_connection.handle;
        const timeout_ms = if (more) turn_ms else self.config.keep_alive_timeout_ms;
        self.repark(&open_connection.wait, handle, timeout_ms) catch self.hangUp(open_connection);
    }

    /// Parks `wait` again. Once parked, it may fire and everything end, `stop` included, before this thread is done
    /// with `self`: hence the hold. `stop` may also have run its cancels before the wait was back: hence the check.
    fn repark(self: *Server, wait: *Wait, handle: ?linux.fd_t, timeout_ms: u32) reactor_module.ParkError!void {
        self.enter();
        defer self.leave();
        try self.reactor.park(wait, handle, timeout_ms);
        if (self.stopping.load(.seq_cst)) _ = self.reactor.cancel(wait);
    }

    fn hangUp(self: *Server, open_connection: *Connection) void {
        if (open_connection.session) |session| {
            session.deinit();
            self.gpa.destroy(session);
            open_connection.session = null;
        }
        self.open_connections[open_connection.index].store(null, .release);
        _ = linux.close(open_connection.handle);
        logger.debug(module_name, "connection closed", .{});
        self.connections.release(.{ .index = open_connection.index, .object = open_connection });
        self.leave();
    }

    fn enter(self: *Server) void {
        _ = self.live.fetchAdd(1, .acq_rel);
    }

    fn leave(self: *Server) void {
        const io = self.io;
        const live = &self.live;
        if (live.fetchSub(1, .acq_rel) == 1) io.futexWake(u32, &live.raw, 1);
    }

    /// Waits until the accept loop and every connection have ended, warning while some are still being served.
    fn settle(self: *Server) void {
        const atomics = @import("concurrency/atomics.zig");
        const every: i96 = @as(i96, @max(self.config.report_ms, 1)) * std.time.ns_per_ms;
        while (true) {
            const left = self.live.load(.acquire);
            if (left == 0) return;
            if (atomics.waitAtMost(self.io, &self.live, left, every)) {
                logger.warn(module_name, "server still waiting for {d} connection(s)", .{self.openCount()});
            }
        }
    }

    /// Connections open now, each with its fiber.
    pub fn openCount(self: *const Server) usize {
        var count: usize = 0;
        for (self.open_connections) |*entry| count += @intFromBool(entry.load(.monotonic) != null);
        return count;
    }

    fn factory(self: *Server) object_pool.Factory(Connection) {
        return .{ .context = self, .create = create, .destroy = destroy, .valid = valid, .noun = "connection buffer" };
    }

    /// A free connection; none also when its buffers cannot be allocated, which waits as if all were in use.
    // coverage: off
    fn lend(self: *Server) ?Connections.Lease {
        return self.connections.tryAcquire() catch null;
    }

    // coverage: off
    fn create(context: *anyopaque) ?*Connection {
        const self: *Server = @ptrCast(@alignCast(context));
        const created = self.gpa.create(Connection) catch return null;
        created.fiber.init(self.reactor, .{ .body = serveFiber, .finished = answered }, .{ .stack_kb = fiber_stack_kb }) catch {
            self.gpa.destroy(created);
            return null;
        };
        return created;
    }

    fn destroy(context: *anyopaque, object: *Connection) void {
        const self: *Server = @ptrCast(@alignCast(context));
        object.fiber.deinit();
        self.gpa.destroy(object);
    }

    fn valid(_: *anyopaque, _: *Connection) bool {
        return true;
    }
};

fn keepAlive(request: *const message.Request) bool {
    const value = request.header("connection") orelse return true;
    return !std.ascii.eqlIgnoreCase(value, "close");
}

/// Nagle off: an answer in more than one write (frames of HTTP/2, a body past the buffer) would wait for the client's
/// delayed acknowledgement. One the system does not take it from goes on as it was.
// coverage: off
fn undelayed(handle: linux.fd_t) void {
    const on: u32 = 1;
    _ = linux.setsockopt(handle, linux.IPPROTO.TCP, linux.TCP.NODELAY, std.mem.asBytes(&on), @sizeOf(u32));
}

/// Accepting then answers `AGAIN` when no connection waits, instead of holding a thread.
// coverage: off
fn nonBlocking(handle: linux.fd_t) error{SystemResources}!void {
    const flags = linux.fcntl(handle, linux.F.GETFL, 0);
    if (linux.errno(flags) != .SUCCESS) return error.SystemResources;
    const non_blocking: u32 = @bitCast(linux.O{ .NONBLOCK = true });
    if (linux.errno(linux.fcntl(handle, linux.F.SETFL, flags | non_blocking)) != .SUCCESS) return error.SystemResources;
}
