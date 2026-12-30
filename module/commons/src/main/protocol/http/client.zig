//! A client of one server over plain HTTP (the TLS, where there is one, is the reverse proxy's in front of the server).
//! One call at a time, on one connection kept open between calls. With `Protocol.auto` the first connection speaks
//! HTTP/2 by prior knowledge; a server that does not answer with its SETTINGS gets a new connection in HTTP/1.1, and the
//! client speaks 1.1 to it from then on. A call that fails on a connection already used (the server closed it while it
//! was idle) is sent again, once, on a new one. Connecting, and each read and write, waits at most `timeout_ms`.
//! Every failure to reach the server (refused, unreachable, timed out, closed midway) is `Unreachable`.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const net = Io.net;

const logger = @import("logger.zig");
const calls = @import("protocol/http/call.zig");
const Call = calls.Call;
const Reply = calls.Reply;
const http1 = @import("protocol/http/http1_client.zig");
const parser = @import("protocol/http/parser.zig");
const Wire = @import("protocol/http/wire.zig").Wire;
const http2 = @import("protocol/http2/client.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.protocol.http";

/// What the client may speak: `auto` tries HTTP/2 first and falls back to HTTP/1.1; `http1` never tries HTTP/2.
pub const Protocol = enum { auto, http1 };

/// The protocol the server answered in.
pub const Spoken = enum { http2, http1 };

/// Which server to call, how long to wait for it and how much to take from it.
pub const Config = struct {
    host: []const u8,
    port: u16,
    /// Longest wait to connect, and for each read and write of a call; 0 is no limit.
    timeout_ms: u32 = 10_000,
    /// Longest wait to connect; null, the same as `timeout_ms`. 0 is no limit.
    connect_timeout_ms: ?u32 = null,
    protocol: Protocol = .auto,
    limits: parser.Limits = .{ .max_body = 64 * 1024 * 1024 },
};

/// Why a call had no reply, the same for both protocols.
pub const Error = error{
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

/// An open connection and its buffers.
const Link = struct {
    wire: Wire,
    http2: ?http2.Connection = null,
    /// A call went through: a failure from now on may be the server closing it while idle.
    used: bool = false,
    in: [16 * 1024]u8,
    out: [16 * 1024]u8,
};

/// Holds at most one connection, opened when a call needs one and kept for the next. Not for concurrent calls.
pub const Client = struct {
    gpa: Allocator,
    io: Io,
    config: Config,
    /// Null until a connection says, with `Protocol.auto`.
    spoken: ?Spoken,
    link: ?*Link = null,
    /// Whether the last failure shows the server did not run the call: it left without reading it or answering.
    untaken: bool = false,

    pub fn init(gpa: Allocator, io: Io, config: Config) Client {
        return .{ .gpa = gpa, .io = io, .config = config, .spoken = if (config.protocol == .http1) .http1 else null };
    }

    pub fn deinit(self: *Client) void {
        self.drop();
    }

    /// Sends `call` and reads its reply, which lives in `arena`.
    pub fn send(self: *Client, arena: Allocator, call: Call) Error!Reply {
        const reused = if (self.link) |link| link.used else false;
        self.untaken = false;
        return self.attempt(arena, call) catch |err| {
            if (!reused or err != error.Unreachable) return err;
            // A call that changes something may have run with its reply late or lost: only one the server left is sent again.
            const reads = call.method == .get or call.method == .head or call.method == .options;
            if (!reads and !self.untaken) return err;
            logger.trace(module_name, "connection closed while idle: calling again", .{});
            return self.attempt(arena, call);
        };
    }

    /// Closes the connection, if one is open; the next call opens another.
    pub fn drop(self: *Client) void {
        const link = self.link orelse return;
        if (link.http2) |*session| session.deinit();
        link.wire.close();
        self.gpa.destroy(link);
        self.link = null;
        logger.debug(module_name, "connection to {s}:{d} closed", .{ self.config.host, self.config.port });
    }

    fn attempt(self: *Client, arena: Allocator, call: Call) Error!Reply {
        const link = try self.connect();
        const authority = try authorityOf(arena, self.config.host, self.config.port);
        if (link.http2) |*session| {
            const reply = session.exchange(arena, &link.wire.reader, &link.wire.writer, authority, call) catch |err| {
                self.drop();
                self.untaken = err == error.PeerLeft or err == error.EndOfStream or err == error.WriteFailed;
                return fromHttp2(err);
            };
            link.used = true;
            if (session.gone) self.drop();
            return reply;
        }
        const answer = http1.exchange(arena, &link.wire.reader, &link.wire.writer, authority, call, self.config.limits) catch |err| {
            self.drop();
            self.untaken = err == error.ConnectionClosed or err == error.WriteFailed;
            return fromHttp1(err);
        };
        link.used = true;
        if (!answer.keep) self.drop();
        return answer.reply;
    }

    /// The open connection, or a new one in the protocol the server speaks.
    fn connect(self: *Client) Error!*Link {
        if (self.link) |link| return link;
        const link = try self.dial();
        if (self.spoken == .http1) return link;
        var session: http2.Connection = .init(self.gpa, self.config.limits);
        if (handshake(&session, link)) |_| {
            link.http2 = session;
            self.spoken = .http2;
            return link;
        } else |err| {
            session.deinit();
            self.drop();
            if (err != error.NotHttp2) return fromHttp2(err);
        }
        // No SETTINGS came back: the server speaks HTTP/1.1, on a new connection.
        logger.debug(module_name, "{s}:{d} does not speak HTTP/2: falling back to HTTP/1.1", .{ self.config.host, self.config.port });
        self.spoken = .http1;
        return self.dial();
    }

    /// A new connection to the server, within the timeout.
    fn dial(self: *Client) Error!*Link {
        const link = try self.gpa.create(Link);
        errdefer self.gpa.destroy(link);
        const stream = try self.reach();
        link.* = .{ .wire = undefined, .in = undefined, .out = undefined };
        link.wire.init(self.io, stream, self.config.timeout_ms, &link.in, &link.out);
        self.link = link;
        logger.debug(module_name, "connection to {s}:{d} opened", .{ self.config.host, self.config.port });
        return link;
    }

    /// The TCP connection, given up after the timeout. Which of the two ends first, and what the other was doing when
    /// cancelled, is the system's timing: its branches cannot all be made to happen in a test.
    // coverage: off
    fn reach(self: *const Client) Error!net.Stream {
        const host = net.HostName.init(self.config.host) catch return error.Unreachable;
        // Whichever ends first: the connection, or the wait for it.
        const Raced = union(enum) {
            connected: net.HostName.ConnectError!net.Stream,
            expired: Io.Cancelable!void,
        };
        var buffer: [2]Raced = undefined;
        var race: Io.Select(Raced) = .init(self.io, &buffer);
        defer while (race.cancel()) |late| switch (late) {
            .connected => |result| if (result) |stream| stream.close(self.io) else |_| {},
            .expired => {},
        };
        race.concurrent(.connected, net.HostName.connect, .{ host, self.io, self.config.port, .{ .mode = .stream } }) catch
            return error.Unreachable;
        const limit = self.config.connect_timeout_ms orelse self.config.timeout_ms;
        if (limit > 0) {
            const wait: Io.Timeout = .{ .duration = .{ .raw = .fromMilliseconds(limit), .clock = .awake } };
            race.concurrent(.expired, Io.Timeout.sleep, .{ wait, self.io }) catch return error.Unreachable;
        }
        const first = race.await() catch return error.Unreachable;
        return switch (first) {
            .connected => |result| result catch |err| {
                logger.debug(module_name, "{s}:{d} not reached: {t}", .{ self.config.host, self.config.port, err });
                return error.Unreachable;
            },
            .expired => error.Unreachable,
        };
    }
};

/// The preface and the SETTINGS both ways.
fn handshake(session: *http2.Connection, link: *Link) http2.Error!void {
    try session.open(&link.wire.writer);
    try session.handshake(&link.wire.reader, &link.wire.writer);
}

/// What `host` (HTTP/1.1) or `:authority` (HTTP/2) says: an IPv6 address goes between brackets.
pub fn authorityOf(arena: Allocator, host: []const u8, port: u16) Allocator.Error![]const u8 {
    if (std.mem.findScalar(u8, host, ':') == null) return std.fmt.allocPrint(arena, "{s}:{d}", .{ host, port });
    return std.fmt.allocPrint(arena, "[{s}]:{d}", .{ host, port });
}

fn fromHttp1(err: http1.Error) Error {
    return switch (err) {
        error.ConnectionClosed, error.ReadFailed, error.WriteFailed => error.Unreachable,
        error.BadResponse => error.BadResponse,
        error.InvalidCall => error.InvalidCall,
        error.HeadTooLarge => error.HeadTooLarge,
        error.BodyTooLarge => error.BodyTooLarge,
        error.OutOfMemory => error.OutOfMemory,
    };
}

fn fromHttp2(err: http2.Error) Error {
    return switch (err) {
        error.EndOfStream, error.ReadFailed, error.WriteFailed, error.PeerLeft, error.Exhausted, error.NotHttp2 => error.Unreachable,
        error.ProtocolError,
        error.FlowControlError,
        error.FrameSizeError,
        error.CompressionError,
        error.StreamClosed,
        error.EnhanceYourCalm,
        error.StreamReset,
        => error.BadResponse,
        error.InvalidCall => error.InvalidCall,
        error.HeadTooLarge => error.HeadTooLarge,
        error.BodyTooLarge => error.BodyTooLarge,
        error.OutOfMemory => error.OutOfMemory,
    };
}
