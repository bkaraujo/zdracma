//! The types of `concurrency/socket`. The functions are in `socket.zig`; a type names the ones that are its methods.
const std = @import("std");
const linux = std.os.linux;

const sockets = @import("concurrency/socket/socket.zig");

/// Why the last read or write of a socket failed.
pub const SocketFailure = enum {
    /// The peer closed the connection.
    closed,
    /// The peer did not answer within `timeout_ms`.
    timeout,
    /// The wait ended without an answer: the reactor closed, or someone canceled it.
    canceled,
    /// The wait could not park (the reactor is full or closed).
    unparked,
    /// The system refused the read or the write (connection reset, broken pipe...).
    broken,
};

/// No connection, whatever the reason.
pub const ConnectError = error{Unreachable};

/// A connection, owner of `fd` until `close`. `failure` keeps why the last read or write that failed did so.
pub const Socket = struct {
    fd: linux.fd_t,
    /// The longest wait for the peer, in ms; 0 is no limit.
    timeout_ms: u32 = 0,
    failure: ?SocketFailure = null,
    /// False once nobody can wait for the peer: a read or write that does not go now fails.
    patient: bool = true,

    /// The socket as a `std.Io.Reader`: use `interface` in place, since `stream` finds the socket from its address.
    pub const Reader = struct {
        socket: *Socket,
        interface: std.Io.Reader,
    };

    /// The socket as a `std.Io.Writer`: use `interface` in place, since `drain` finds the socket from its address.
    pub const Writer = struct {
        socket: *Socket,
        interface: std.Io.Writer,
    };

    pub const init = sockets.init;
    pub const connect = sockets.connect;
    pub const close = sockets.close;
    pub const reader = sockets.reader;
    pub const writer = sockets.writer;
    pub const receive = sockets.receive;
    pub const send = sockets.send;
};
