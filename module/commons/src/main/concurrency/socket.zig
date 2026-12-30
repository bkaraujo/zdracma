//! `Socket`: a stream socket read and written without blocking (each call, whatever the mode of the descriptor); a read
//! or write that would block waits with `fiber.readable` or `fiber.writable`: parked on the `Reactor` in a fiber, so the
//! thread goes on with other work, and `poll` outside one. Its `Reader` and `Writer` are `std.Io` interfaces, so protocol
//! code (the PostgreSQL driver, the HTTP server) uses them as any stream. Linux only.
const std = @import("std");
const linux = std.os.linux;
const net = std.Io.net;

const fiber = @import("concurrency/fiber.zig");
const logger = @import("logger.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.concurrency";

/// Why the last read or write failed.
pub const Failure = enum {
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
    failure: ?Failure = null,
    /// False once nobody can wait for the peer: a read or write that does not go now fails.
    patient: bool = true,

    /// Takes `fd`, a connected stream socket, and makes it non-blocking.
    pub fn init(fd: linux.fd_t, timeout_ms: u32) ConnectError!Socket {
        try unblock(fd);
        return .{ .fd = fd, .timeout_ms = timeout_ms };
    }

    /// Connects to `host:port`, waiting up to `timeout_ms` for each address. An IP address connects without blocking the
    /// thread; a name is looked up by `io`, which blocks it, and its addresses are then tried in turn. The system
    /// watches the connection (`watch`): a peer that vanishes is noticed even while nothing is sent.
    pub fn connect(io: std.Io, host: []const u8, port: u16, timeout_ms: u32) ConnectError!Socket {
        const name = if (std.mem.eql(u8, host, "localhost")) "127.0.0.1" else host;
        const address = net.IpAddress.parse(name, port) catch return resolve(io, name, port, timeout_ms);
        return reach(address, timeout_ms);
    }

    // coverage: off
    fn reach(address: net.IpAddress, timeout_ms: u32) ConnectError!Socket {
        var socket: Socket = .{ .fd = try open(address), .timeout_ms = timeout_ms };
        errdefer socket.close();
        try socket.dial(address);
        return socket;
    }

    pub fn close(self: *Socket) void {
        _ = linux.close(self.fd);
    }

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

    /// The socket must not move while the reader is in use.
    pub fn reader(self: *Socket, buffer: []u8) Reader {
        return .{ .socket = self, .interface = .{ .vtable = &.{ .stream = stream }, .buffer = buffer, .seek = 0, .end = 0 } };
    }

    /// The socket must not move while the writer is in use.
    pub fn writer(self: *Socket, buffer: []u8) Writer {
        return .{ .socket = self, .interface = .{ .vtable = &.{ .drain = drain }, .buffer = buffer } };
    }

    /// Reads what has come, at least one byte; 0 when the peer closed.
    pub fn receive(self: *Socket, into: []u8) error{ReadFailed}!usize {
        while (true) {
            const result = linux.recvfrom(self.fd, into.ptr, into.len, linux.MSG.DONTWAIT, null, null);
            switch (linux.errno(result)) {
                .SUCCESS => {
                    if (result == 0) self.failure = .closed;
                    return result;
                },
                // Interrupted: waiting again is harmless, the data that came is ready at once.
                .AGAIN, .INTR => self.pause(.readable) catch return error.ReadFailed,
                else => return self.fail(.broken, error.ReadFailed),
            }
        }
    }

    /// Writes what fits now, at least one byte.
    pub fn send(self: *Socket, bytes: []const u8) error{WriteFailed}!usize {
        while (true) {
            const result = linux.sendto(self.fd, bytes.ptr, bytes.len, linux.MSG.NOSIGNAL | linux.MSG.DONTWAIT, null, 0);
            switch (linux.errno(result)) {
                .SUCCESS => return result,
                .AGAIN, .INTR => self.pause(.writable) catch return error.WriteFailed,
                else => return self.fail(.broken, error.WriteFailed),
            }
        }
    }

    /// Connects to `address`, waiting for the handshake as for a write.
    // coverage: off
    fn dial(self: *Socket, address: net.IpAddress) ConnectError!void {
        if (try start(self.fd, address)) return;
        try self.pause(.writable);
        try settled(self.fd);
    }

    /// Waits until the socket is ready for `interest`; `failure` says why when it cannot be.
    fn pause(self: *Socket, interest: fiber.Interest) error{Unreachable}!void {
        if (!self.patient) return self.fail(.timeout, error.Unreachable);
        const outcome = switch (interest) {
            .readable => fiber.readable(self.fd, self.timeout_ms),
            .writable => fiber.writable(self.fd, self.timeout_ms),
        } catch return self.fail(.unparked, error.Unreachable);
        switch (outcome) {
            .ready => {},
            .timeout => return self.fail(.timeout, error.Unreachable),
            .canceled => return self.fail(.canceled, error.Unreachable),
        }
    }

    fn fail(self: *Socket, failure: Failure, err: anytype) @TypeOf(err) {
        logger.trace(module_name, "socket {t}", .{failure});
        self.failure = failure;
        return err;
    }
};

fn stream(r: *std.Io.Reader, w: *std.Io.Writer, limit: std.Io.Limit) std.Io.Reader.StreamError!usize {
    const self: *Socket.Reader = @fieldParentPtr("interface", r);
    const into = limit.slice(try w.writableSliceGreedy(1));
    const count = try self.socket.receive(into);
    if (count == 0) return error.EndOfStream;
    w.advance(count);
    return count;
}

/// Sends the buffer first, then the first slice of `data` that is not empty, then one copy of the pattern: each call
/// writes what one `send` takes, and the caller comes back for the rest.
fn drain(w: *std.Io.Writer, data: []const []const u8, splat: usize) std.Io.Writer.Error!usize {
    const self: *Socket.Writer = @fieldParentPtr("interface", w);
    const buffered = w.buffered();
    if (buffered.len > 0) return w.consume(try self.socket.send(buffered));
    for (data[0 .. data.len - 1]) |bytes| {
        if (bytes.len > 0) return self.socket.send(bytes);
    }
    const pattern = data[data.len - 1];
    if (splat == 0 or pattern.len == 0) return 0;
    return self.socket.send(pattern);
}

/// A non-blocking stream socket for `address`, with Nagle off: the queries are small and wait for their answer.
// coverage: off
fn open(address: net.IpAddress) ConnectError!linux.fd_t {
    const family: u32 = switch (address) {
        .ip4 => linux.AF.INET,
        .ip6 => linux.AF.INET6,
    };
    const result = linux.socket(family, linux.SOCK.STREAM | linux.SOCK.NONBLOCK | linux.SOCK.CLOEXEC, 0);
    if (linux.errno(result) != .SUCCESS) return refused("socket", linux.errno(result));
    const fd: linux.fd_t = @intCast(result);
    set(fd, linux.IPPROTO.TCP, linux.TCP.NODELAY, 1);
    watch(fd);
    return fd;
}

/// A peer silent to the probes of the system, or to what was sent, for a minute is gone: the socket then fails, whoever
/// waits on it wakes, and an idle one fails at its next use.
// coverage: off
fn watch(fd: linux.fd_t) void {
    set(fd, linux.SOL.SOCKET, linux.SO.KEEPALIVE, 1);
    set(fd, linux.IPPROTO.TCP, linux.TCP.KEEPIDLE, 30);
    set(fd, linux.IPPROTO.TCP, linux.TCP.KEEPINTVL, 10);
    set(fd, linux.IPPROTO.TCP, linux.TCP.KEEPCNT, 3);
    set(fd, linux.IPPROTO.TCP, linux.TCP.USER_TIMEOUT, 60_000);
}

/// An option of the socket; one the system does not take is left as it was.
// coverage: off
fn set(fd: linux.fd_t, level: i32, option: u32, value: u32) void {
    _ = linux.setsockopt(fd, level, option, std.mem.asBytes(&value), @sizeOf(u32));
}

/// Starts connecting; true when it already connected, false when it goes on in the background.
// coverage: off
fn start(fd: linux.fd_t, address: net.IpAddress) ConnectError!bool {
    const result = switch (address) {
        .ip4 => |ip4| linux.connect(fd, &linux.sockaddr.in{
            .port = std.mem.nativeToBig(u16, ip4.port),
            .addr = @bitCast(ip4.bytes),
        }, @sizeOf(linux.sockaddr.in)),
        .ip6 => |ip6| linux.connect(fd, &linux.sockaddr.in6{
            .port = std.mem.nativeToBig(u16, ip6.port),
            .flowinfo = ip6.flow,
            .addr = ip6.bytes,
            .scope_id = ip6.interface.index,
        }, @sizeOf(linux.sockaddr.in6)),
    };
    return switch (linux.errno(result)) {
        .SUCCESS => true,
        .INPROGRESS => false,
        else => |errno| refused("connect", errno),
    };
}

/// Whether the connection started by `dial` went through, once the socket can be written.
// coverage: off
fn settled(fd: linux.fd_t) ConnectError!void {
    var code: i32 = 0;
    var length: linux.socklen_t = @sizeOf(i32);
    const result = linux.getsockopt(fd, linux.SOL.SOCKET, linux.SO.ERROR, std.mem.asBytes(&code), &length);
    if (linux.errno(result) != .SUCCESS) return refused("getsockopt", linux.errno(result));
    if (code != 0) return refused("connect", @enumFromInt(code));
}

/// Looks `name` up through `io` and connects to the first of its addresses that answers.
// coverage: off
fn resolve(io: std.Io, name: []const u8, port: u16, timeout_ms: u32) ConnectError!Socket {
    const host = net.HostName.init(name) catch return error.Unreachable;
    var buffer: [32]net.HostName.LookupResult = undefined;
    var found: std.Io.Queue(net.HostName.LookupResult) = .init(&buffer);
    var lookup = io.async(net.HostName.lookup, .{ host, io, &found, .{ .port = port } });
    defer lookup.cancel(io) catch {};
    while (found.getOne(io)) |result| switch (result) {
        .address => |address| return Socket.reach(address, timeout_ms) catch continue,
        .canonical_name => {},
    } else |_| {}
    logger.debug(module_name, "cannot connect to a host name", .{});
    return error.Unreachable;
}

/// Turns `fd` non-blocking.
// coverage: off
fn unblock(fd: linux.fd_t) ConnectError!void {
    const flags = linux.fcntl(fd, linux.F.GETFL, 0);
    if (linux.errno(flags) != .SUCCESS) return refused("fcntl", linux.errno(flags));
    const nonblocking: u32 = @bitCast(linux.O{ .NONBLOCK = true });
    const result = linux.fcntl(fd, linux.F.SETFL, flags | nonblocking);
    if (linux.errno(result) != .SUCCESS) return refused("fcntl", linux.errno(result));
}

// coverage: off
fn refused(call: []const u8, errno: linux.E) ConnectError {
    logger.debug(module_name, "socket {s} failed: {t}", .{ call, errno });
    return error.Unreachable;
}
