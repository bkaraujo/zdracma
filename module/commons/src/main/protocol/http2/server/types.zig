//! The types of the server's side of a connection of HTTP/2. The functions are in the other files of the directory; a type
//! names the ones that are its methods, so that `session.step(...)` reaches `session.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const http = @import("protocol/http/message/types.zig");
const Pace = @import("protocol/http/server/types.zig").Pace;
const Limits = @import("protocol/http/wire/types.zig").Limits;
const hpack = @import("protocol/http2/hpack/types.zig");
const sessions = @import("protocol/http2/server/session.zig");
const wire = @import("protocol/http2/wire/types.zig");

/// Why the fields of a stream make no request, and what the client gets for it.
pub const RequestError = error{
    /// Not a valid request of HTTP/2: the stream is reset with PROTOCOL_ERROR.
    Malformed,
    /// Answered 405, as in HTTP/1.1.
    MethodNotAllowed,
    /// More fields, or more bytes of fields, than the limits: answered 431.
    HeadTooLarge,
    /// A path that does not decode: answered 400.
    BadRequest,
    OutOfMemory,
};

/// The pseudo-fields of a request (`:method` and the others) as they arrive; null while one has not come.
pub const Pseudo = struct {
    method: ?[]const u8 = null,
    scheme: ?[]const u8 = null,
    path: ?[]const u8 = null,
    authority: ?[]const u8 = null,
};

/// Answers one request; the response lives in `arena`.
pub const Respond = struct {
    context: ?*anyopaque = null,
    call: *const fn (context: ?*anyopaque, arena: Allocator, request: *http.Request) http.Response,
};

/// The limits of one connection; the HTTP server fills it from its own.
pub const SessionConfig = struct {
    limits: Limits = .{},
    /// Streams open at once; a client that opens more has the new ones refused (REFUSED_STREAM).
    max_concurrent_streams: u32 = 100,
    /// The size of the HPACK table the client's encoder may fill.
    header_table_size: u32 = 4096,
    /// Bytes the streams of the connection may hold together: the bodies still arriving and the answers the client does
    /// not take yet. Past it a body is answered 503 and a new stream refused, whoever opened the others.
    max_memory: usize = 64 * 1024 * 1024,
    /// Held by the streams of every connection that shares it, and the most they may hold together: many
    /// connections within `max_memory` each would otherwise add up without a limit. Null counts this one only.
    total: ?*std.atomic.Value(usize) = null,
    max_total_memory: usize = 256 * 1024 * 1024,
    /// How long a request may take to arrive as a whole (`Pace.grace_ms`); past it its stream is reset. 0 is no limit.
    arrival_ms: u32 = 0,
    /// How long the client may take to accept an answer that its windows hold, as `arrival_ms` with a request: the
    /// grace, and more as the answer goes; past it the stream is reset. 0 is no limit.
    drain_ms: u32 = 0,
    /// Frames in a row, within `idle_window_ms`, that ask for work and carry nothing (PING, SETTINGS, RST_STREAM, empty
    /// DATA...); past them the client is flooding, and the connection ends with ENHANCE_YOUR_CALM.
    max_idle_frames: u32 = 1000,
};

/// Streams reset before the client ended them that the session remembers: the trailers of one may still be on their way.
pub const cut_streams = 128;

/// One request to the server and its answer, from the first HEADERS to the last byte sent. The session allocates and
/// frees it.
pub const ServerStream = struct {
    id: u31,
    arena: std.heap.ArenaAllocator,
    state: enum { headers, body, answering } = .headers,
    /// Beyond `max_concurrent_streams`: its block is decoded, to keep HPACK in step, and the stream reset.
    refused: bool = false,
    /// Reset before: only its trailers are read, to keep HPACK in step.
    gone: bool = false,
    /// The client ended its side (END_STREAM).
    ended: bool = false,
    /// Of its request, until `ended`.
    pace: Pace,
    /// Of its answer, once there is one: what the client has accepted of it.
    drain: Pace = .{},
    /// The most its body may have (`Limits.bodyOf`).
    max_body: usize = 0,
    block: std.ArrayList(u8) = .empty,
    fields: []const hpack.Field = &.{},
    /// Grows in the `gpa`: the arena would keep every size it had.
    body: std.ArrayList(u8) = .empty,
    /// What `Session.held` counts of it.
    held: usize = 0,
    /// What the client lets this side send on the stream; negative when SETTINGS shrank it.
    window: i64,
    /// The part of the answer's body not written yet.
    pending: []const u8 = "",
};

/// What ends a session. `PeerLeft`: the client is leaving, which is answered with a GOAWAY of no error.
pub const SessionError = wire.ConnectionError || std.Io.Reader.Error || std.Io.Writer.Error || Allocator.Error || error{PeerLeft};

/// The server's side of one connection and its open streams. The reader and the writer are the caller's, given to each
/// step.
pub const Session = struct {
    gpa: Allocator,
    config: SessionConfig,
    respond: Respond,
    decoder: hpack.Decoder,
    encoder: hpack.Encoder = .{},
    /// The settings of the client.
    peer: wire.Settings = .{},
    streams: std.ArrayList(*ServerStream) = .empty,
    /// Bytes the streams hold, for `SessionConfig.max_memory`.
    held: usize = 0,
    /// The last streams reset before the client ended them, 0 where there is none, and where the next one goes.
    cut: [cut_streams]u31 = @splat(0),
    cut_next: usize = 0,
    /// The highest stream the client opened.
    last_stream: u31 = 0,
    /// What the client lets this side send on the connection.
    window: i64 = wire.default_window,
    /// The stream whose header block goes on in CONTINUATION frames.
    continuing: ?*ServerStream = null,
    /// The frames that carried nothing since the last one that did, and when they began to be counted.
    idle_frames: u32 = 0,
    idle_since_ms: i64 = 0,
    payload: [wire.min_frame_size]u8 = undefined,

    pub const init = sessions.init;
    pub const deinit = sessions.deinit;
    pub const open = sessions.open;
    pub const step = sessions.step;
    pub const goAway = sessions.goAway;
};
