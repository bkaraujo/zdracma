// imports: 12
//! The types of the server of HTTP and of its meter, with the constants they are made of. The functions are in the other
//! files of the directory; a type names the ones that are its methods, so that `server.start(...)` reaches
//! `server/server.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const linux = std.os.linux;

const Fiber = @import("concurrency/fiber.zig").Fiber;
const object_pool = @import("concurrency/object_pool.zig");
const Periodic = @import("concurrency/periodic.zig").Periodic;
const reactors = @import("concurrency/reactor.zig");
const links = @import("concurrency/socket.zig");
const http = @import("protocol/http/message/types.zig");
const meters = @import("protocol/http/server/meter.zig");
const paces = @import("protocol/http/server/pace.zig");
const servers = @import("protocol/http/server/server.zig");
const sockets = @import("protocol/http/server/socket.zig");
const wire = @import("protocol/http/wire/types.zig");
const http2 = @import("protocol/http2.zig");

/// The time given to one request: `grace_ms` from `began_ms`, plus what the bytes `received` so far earned.
pub const Pace = struct {
    /// 0 is no limit.
    grace_ms: u32 = 0,
    began_ms: i64 = 0,
    received: u64 = 0,

    pub const start = paces.start;
    pub const late = paces.late;
    pub const wait = paces.wait;
};

/// The server's end of a connection. It neither owns the handle, which the server closes, nor the buffers.
pub const Socket = struct {
    link: links.Socket,
    reader: Io.Reader,
    writer: Io.Writer,
    /// Of the request being read; its owner starts it.
    pace: Pace = .{},
    timeout_ms: u32,

    pub const init = sockets.init;
};

/// The end of the chain. `context` is yours; return an error and `ServerConfig.on_failure` answers.
pub const Handler = struct {
    context: ?*anyopaque = null,
    call: *const fn (context: ?*anyopaque, arena: Allocator, request: *http.Request) anyerror!http.Response,
};

/// A link: decides whether to call `next.run`, and may change the request or the response around it.
pub const Filter = struct {
    context: ?*anyopaque = null,
    call: *const fn (context: ?*anyopaque, arena: Allocator, request: *http.Request, next: Next) anyerror!http.Response,
};

/// What is left of the chain after a filter: the filters that follow it, then the handler.
pub const Next = struct {
    filters: []const Filter,
    handler: Handler,

    pub const run = servers.run;
};

/// What the server runs and its limits. The slices and contexts are the caller's and must outlive the server.
pub const ServerConfig = struct {
    handler: Handler,
    /// The IP the server listens on, IPv4 or IPv6, as a literal: loopback by default; `0.0.0.0` (or `::`) takes every
    /// interface, as in a container.
    address: []const u8 = "127.0.0.1",
    filters: []const Filter = &.{},
    limits: wire.Limits = .{},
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
    /// Bytes the HTTP/2 streams of every connection may hold together (`http2.SessionConfig.max_total_memory`).
    max_stream_memory: usize = 256 * 1024 * 1024,
    /// How often `stop` warns while connections are still being served.
    report_ms: u32 = 5000,
    /// Answer for a handler or filter that failed; the default is 500 without a body (never leak the error).
    on_failure: *const fn (err: anyerror) http.Response = servers.internalError,
};

/// One accepted connection, with its buffers; reused for the next one.
pub const ServerConnection = struct {
    server: *Server,
    index: u32,
    handle: linux.fd_t,
    wait: reactors.Wait,
    socket: Socket,
    /// Until its first bytes say which protocol the connection speaks.
    protocol: enum { unknown, http1, http2 },
    /// The state of HTTP/2, while the connection speaks it.
    session: ?*http2.Session,
    in: [8192]u8,
    out: [4096]u8,
    /// Where its requests are answered; kept, with its stack, while the connection's buffers are.
    fiber: Fiber,
    /// Whether the connection stays open once the fiber has answered what had arrived.
    alive: bool,
    /// It left requests or frames in its buffer to give the thread to others: it goes on in `turn_ms`.
    unfinished: bool,
};

/// The buffers of the connections, at most `ServerConfig.max_connections`; a lease lasts while its connection is open.
pub const Connections = object_pool.ObjectPool(ServerConnection);

/// Stack of the fiber of each connection: handlers, filters and the database driver run on it. Only the pages a request
/// touches take memory.
pub const fiber_stack_kb = 512;

/// One listener and its connections. The reactor and the connections keep pointers to it while it runs.
pub const Server = struct {
    gpa: Allocator,
    io: Io,
    config: ServerConfig,
    reactor: *reactors.Reactor = undefined,
    /// Set while the server runs; the fields below it are valid only then.
    listener: ?Io.net.Server = null,
    listen_handle: linux.fd_t = -1,
    connections: Connections = undefined,
    /// The connection of each lease, for `stop` to wake those parked.
    open_connections: []std.atomic.Value(?*ServerConnection) = &.{},
    upkeep: Periodic = undefined,
    accepting: reactors.Wait = .{ .task = .{ .run = servers.acceptTask } },
    /// The accept loop, each open connection and each thread parking one; `stop` waits for 0.
    live: std.atomic.Value(u32) = .init(0),
    stopping: std.atomic.Value(bool) = .init(false),
    saturated: std.atomic.Value(bool) = .init(false),
    /// What the HTTP/2 streams of all connections hold.
    stream_bytes: std.atomic.Value(usize) = .init(0),
    /// The system refused the last connection: said in the log once, not at each try. Only the accept loop touches it.
    refusing: bool = false,
    port_number: u16 = 0,

    pub const init = servers.init;
    pub const start = servers.start;
    pub const port = servers.port;
    pub const stop = servers.stop;
    pub const exchange = servers.exchange;
    pub const connection = servers.connection;
    pub const openCount = servers.openCount;
};

/// The upper bound of each range of time of a `Meter`, in microseconds; one more range holds what passed the last.
pub const bounds_us = [_]u32{
    500,     1_000,   2_000,   5_000,     10_000,    20_000,    50_000,
    100_000, 200_000, 500_000, 1_000_000, 2_000_000, 5_000_000, 10_000_000,
};
/// Ranges of time counted: one per bound, and the one past the last bound.
pub const ranges = bounds_us.len + 1;

/// Minutes a `Meter` keeps: the one running and the five before it.
pub const slots = 6;
/// Minutes a `Report` covers: the one running and the four before it.
pub const report_minutes = 5;

/// The counters of one minute, in the place `minute % slots` of the table.
pub const Slot = struct {
    /// The minute (since the epoch of the clock) whose counts the slot holds; -1 for none yet.
    minute: std.atomic.Value(i64) = .init(-1),
    /// By the first digit of the status: 1xx to 5xx.
    classes: [5]std.atomic.Value(u32) = @splat(.init(0)),
    /// By the range of time of `meter.rangeOf`.
    times: [ranges]std.atomic.Value(u32) = @splat(.init(0)),
};

/// One minute as a report shows it; the times are the upper bound of the range where the share falls, in
/// microseconds; null when no request was recorded, or the share passed the last bound.
pub const Minute = struct {
    /// Milliseconds of the clock of `record` when the minute began.
    start_ms: i64,
    total: u32 = 0,
    classes: [5]u32 = @splat(0),
    p50_us: ?u32 = null,
    p95_us: ?u32 = null,
    p99_us: ?u32 = null,
};

/// The figures of the last `report_minutes`, each one and all together; a copy, apart from the counters.
pub const Report = struct {
    /// Oldest first; the last is the minute running.
    minutes: [report_minutes]Minute,
    /// The whole window.
    total: u32 = 0,
    classes: [5]u32 = @splat(0),
    p50_us: ?u32 = null,
    p95_us: ?u32 = null,
    p99_us: ?u32 = null,
};

/// The table of counters, shared by every thread that answers requests. It must outlive the server that runs `filter`.
pub const Meter = struct {
    slots: [slots]Slot = @splat(.{}),
    /// Where `filter` reads the time; a test gives its own.
    clock: *const fn () i64 = meters.monotonicMicros,

    pub const record = meters.record;
    pub const report = meters.report;
    pub const filter = meters.filter;
};
