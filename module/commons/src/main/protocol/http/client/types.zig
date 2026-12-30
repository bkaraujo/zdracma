//! The types of the client of HTTP. The functions are in the other files of the directory; a type names the ones that are
//! its methods, so that `client.send(...)` reaches `client/client.zig`.
const std = @import("std");
const Io = std.Io;

const calls = @import("protocol/http/client/call.zig");
const clients = @import("protocol/http/client/client.zig");
const sockets = @import("protocol/http/client/socket.zig");
const http = @import("protocol/http/message/types.zig");
const wire = @import("protocol/http/wire/types.zig");
const http2 = @import("protocol/http2.zig");

/// What the caller asks of the server. It only borrows its slices.
pub const Call = struct {
    method: http.Method,
    /// The target as it goes on the wire: path and query, already encoded.
    path: []const u8,
    /// Fields of the caller; `host`, `content-length` and the fields of the connection are the client's.
    headers: []const http.Entry = &.{},
    body: []const u8 = "",

    pub const sized = calls.sized;
};

/// What the server answered; its fields and body live in the arena given to the client.
pub const Reply = struct {
    status: http.Status,
    headers: http.Headers = .{},
    body: []const u8 = "",

    pub const header = calls.header;
};

/// Why an exchange of HTTP/1.1 failed. The connection is then of no more use: `client.zig` drops it.
pub const ExchangeError = error{
    /// A path or a field that would break the request line or the head.
    InvalidCall,
    WriteFailed,
    /// The server closed before a whole reply.
    ConnectionClosed,
    ReadFailed,
    /// Not a reply of HTTP/1.1.
    BadResponse,
    HeadTooLarge,
    BodyTooLarge,
    OutOfMemory,
};

/// The reply, and what becomes of the connection it came on.
pub const Answer = struct {
    reply: Reply,
    /// Whether the connection can carry the next call.
    keep: bool,
};

/// The client's end of a connection. It owns the stream, closed by `close`; the buffers are the caller's.
pub const Socket = struct {
    io: Io,
    stream: Io.net.Stream,
    timeout: Io.Timeout,
    reader: Io.Reader,
    writer: Io.Writer,
    /// Why the last read or write failed: `Timeout`, or the error of the system.
    failure: ?anyerror = null,

    pub const init = sockets.init;
    pub const close = sockets.close;
};

/// What the client may speak: `auto` tries HTTP/2 first and falls back to HTTP/1.1; `http1` never tries HTTP/2.
pub const Protocol = enum { auto, http1 };

/// The protocol the server answered in.
pub const Spoken = enum { http2, http1 };

/// Which server to call, how long to wait for it and how much to take from it.
pub const ClientConfig = struct {
    host: []const u8,
    port: u16,
    /// Longest wait to connect, and for each read and write of a call; 0 is no limit.
    timeout_ms: u32 = 10_000,
    /// Longest wait to connect; null, the same as `timeout_ms`. 0 is no limit.
    connect_timeout_ms: ?u32 = null,
    protocol: Protocol = .auto,
    limits: wire.Limits = .{ .max_body = 64 * 1024 * 1024 },
};

/// Why a call had no reply, the same for both protocols.
pub const ClientError = error{
    /// The server could not be reached, or stopped answering.
    Unreachable,
    /// The server answered something that is not HTTP.
    BadResponse,
    /// A path or a field that cannot go in a call.
    InvalidCall,
    HeadTooLarge,
    BodyTooLarge,
    OutOfMemory,
};

/// An open connection of the client and its buffers.
pub const Link = struct {
    socket: Socket,
    http2: ?http2.Connection = null,
    /// A call went through: a failure from now on may be the server closing it while idle.
    used: bool = false,
    in: [16 * 1024]u8,
    out: [16 * 1024]u8,
};

/// Holds at most one connection, opened when a call needs one and kept for the next. Not for concurrent calls.
pub const Client = struct {
    gpa: std.mem.Allocator,
    io: Io,
    config: ClientConfig,
    /// Null until a connection says, with `Protocol.auto`.
    spoken: ?Spoken,
    link: ?*Link = null,
    /// Whether the last failure shows the server did not run the call: it left without reading it or answering.
    untaken: bool = false,

    pub const init = clients.init;
    pub const deinit = clients.deinit;
    pub const send = clients.send;
    pub const drop = clients.drop;
};
