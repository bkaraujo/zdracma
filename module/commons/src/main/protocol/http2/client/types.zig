//! The types of the client's side of a connection of HTTP/2. The functions are in `connection.zig`; a type names the ones
//! that are its methods.
const std = @import("std");

const Reply = @import("protocol/http/client/types.zig").Reply;
const Limits = @import("protocol/http/wire/types.zig").Limits;
const connections = @import("protocol/http2/client/connection.zig");
const hpack = @import("protocol/http2/hpack/types.zig");
const wire = @import("protocol/http2/wire/types.zig");

/// Why a call of the client had no reply; whatever it is, the connection is to be closed.
pub const ClientError = wire.ConnectionError || std.Io.Reader.Error || std.Io.Writer.Error || std.mem.Allocator.Error || error{
    /// The server did not open with its SETTINGS: it does not speak HTTP/2.
    NotHttp2,
    /// The server sent GOAWAY before taking the call: it was not processed, and may be sent again on a new connection.
    PeerLeft,
    /// The server reset the stream of the call.
    StreamReset,
    /// A path or a field that cannot go in the call.
    InvalidCall,
    HeadTooLarge,
    BodyTooLarge,
    /// No stream ids left on this connection: open another.
    Exhausted,
};

/// The stream of the call the client is making.
pub const ClientStream = struct {
    id: u31,
    /// What the server lets this side send on the stream.
    window: i64,
    reply: ?Reply = null,
    block: std.ArrayList(u8) = .empty,
    /// The header block goes on in CONTINUATION frames.
    continuing: bool = false,
    /// The header block being read ends the stream.
    ending: bool = false,
    body: std.ArrayList(u8) = .empty,
    done: bool = false,
};

/// What the client keeps of its connection between calls: the compression tables, the settings and the send window.
/// The reader and the writer are the caller's, given to each step.
pub const Connection = struct {
    limits: Limits,
    decoder: hpack.Decoder,
    encoder: hpack.Encoder = .{},
    /// The settings of the server.
    peer: wire.Settings = .{},
    /// What the server lets this side send on the connection.
    window: i64 = wire.default_window,
    next_stream: u31 = 1,
    /// The server said GOAWAY: no new call on this connection.
    gone: bool = false,
    payload: [wire.min_frame_size]u8 = undefined,

    pub const init = connections.init;
    pub const deinit = connections.deinit;
    pub const open = connections.open;
    pub const handshake = connections.handshake;
    pub const exchange = connections.exchange;
};
