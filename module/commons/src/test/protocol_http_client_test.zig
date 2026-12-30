const std = @import("std");
const io = testing.io;
const net = std.Io.net;
const testing = std.testing;

const reactor_module = @import("concurrency/reactor.zig");
const thread_pool = @import("concurrency/thread_pool.zig");
const http = @import("protocol/http.zig");
const frame = @import("protocol/http2/wire/frame.zig");
const http2 = @import("protocol/http2/wire/types.zig");

fn echo(_: ?*anyopaque, _: std.mem.Allocator, request: *http.Request) anyerror!http.Response {
    return http.Response.init(.ok, request.body);
}

/// The threads, the reactor and the server of `protocol/http`.
const Running = struct {
    pool: thread_pool.ThreadPool,
    reactor: reactor_module.Reactor,
    server: http.Server,

    fn start(self: *Running, config: http.ServerConfig) !void {
        self.pool = try thread_pool.ThreadPool.init(testing.allocator, io, .{ .size = 2 });
        self.reactor = try reactor_module.Reactor.init(testing.allocator, io, &self.pool, .{ .slots = 16 });
        try self.pool.start();
        try self.reactor.start();
        self.server = http.Server.init(testing.allocator, io, config);
        try self.server.start(0, &self.reactor);
    }

    fn stop(self: *Running) void {
        self.server.stop();
        self.reactor.deinit();
        self.pool.deinit();
    }
};

/// A server that says exactly what the test wrote, on each connection it accepts in turn.
const Fake = struct {
    listener: net.Server,
    thread: std.Thread = undefined,
    /// What each connection gets, after its first `expect` bytes are read; null closes it with a reset.
    replies: []const ?[]const u8,
    expect: usize = 1,
    /// Keep the connection open, silent, for this long after the reply.
    hold_ms: u32 = 0,

    fn start(self: *Fake) !void {
        const address: net.IpAddress = .{ .ip4 = .loopback(0) };
        self.listener = try address.listen(io, .{ .reuse_address = true });
        self.thread = try std.Thread.spawn(.{}, serve, .{self});
    }

    fn port(self: *const Fake) u16 {
        return self.listener.socket.address.getPort();
    }

    fn stop(self: *Fake) void {
        self.thread.join();
        self.listener.deinit(io);
    }

    fn serve(self: *Fake) void {
        for (self.replies) |reply| {
            const stream = self.listener.accept(io) catch return;
            var in: [1024]u8 = undefined;
            var reader = stream.reader(io, &in);
            reader.interface.fill(self.expect) catch {};
            const bytes = reply orelse {
                const linger = std.posix.linger{ .onoff = 1, .linger = 0 };
                std.posix.setsockopt(stream.socket.handle, std.posix.SOL.SOCKET, std.posix.SO.LINGER, std.mem.asBytes(&linger)) catch {};
                stream.close(io);
                continue;
            };
            var out: [1024]u8 = undefined;
            var writer = stream.writer(io, &out);
            writer.interface.writeAll(bytes) catch {};
            writer.interface.flush() catch {};
            if (self.hold_ms > 0) std.Io.sleep(io, .fromMilliseconds(self.hold_ms), .awake) catch {};
            stream.close(io);
        }
    }
};

fn call(client: *http.Client, arena: std.mem.Allocator, path: []const u8, body: []const u8) http.ClientError![]const u8 {
    const reply = try client.send(arena, .{ .method = .post, .path = path, .body = body });
    return reply.body;
}

test "HTTP/2 to a server that speaks it, on one connection kept between calls" {
    var running: Running = undefined;
    try running.start(.{ .handler = .{ .call = echo } });
    defer running.stop();
    var client = http.Client.init(testing.allocator, io, .{ .host = "127.0.0.1", .port = running.server.port(), .timeout_ms = 0 });
    defer client.deinit();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    try testing.expectEqualStrings("one", try call(&client, arena.allocator(), "/a", "one"));
    const link = client.link;
    try testing.expectEqualStrings("two", try call(&client, arena.allocator(), "/b", "two"));
    try testing.expectEqual(link, client.link);
    try testing.expectEqual(http.Spoken.http2, client.spoken.?);
}

test "HTTP/1.1 when the configuration says so" {
    var running: Running = undefined;
    try running.start(.{ .handler = .{ .call = echo } });
    defer running.stop();
    var client = http.Client.init(testing.allocator, io, .{ .host = "localhost", .port = running.server.port(), .protocol = .http1 });
    defer client.deinit();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    try testing.expectEqualStrings("one", try call(&client, arena.allocator(), "/a", "one"));
    try testing.expectEqualStrings("two", try call(&client, arena.allocator(), "/a", "two"));
    try testing.expectEqual(http.Spoken.http1, client.spoken.?);
}

test "a connection the server closed while idle is replaced, once" {
    var running: Running = undefined;
    try running.start(.{ .handler = .{ .call = echo }, .keep_alive_timeout_ms = 150 });
    defer running.stop();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    for ([_]http.Protocol{ .auto, .http1 }) |protocol| {
        var client = http.Client.init(testing.allocator, io, .{ .host = "127.0.0.1", .port = running.server.port(), .protocol = protocol });
        defer client.deinit();
        try testing.expectEqualStrings("a", try call(&client, arena.allocator(), "/a", "a"));
        try std.Io.sleep(io, .fromMilliseconds(400), .awake);
        try testing.expectEqualStrings("b", try call(&client, arena.allocator(), "/a", "b"));
        // A call refused on a used connection is not sent again.
        try testing.expectError(error.InvalidCall, client.send(arena.allocator(), .{ .method = .get, .path = "x" }));
    }
}

test "a server that does not speak HTTP/2 is spoken to in HTTP/1.1 from then on" {
    var fake: Fake = .{ .listener = undefined, .expect = http2.preface.len + 21, .replies = &.{
        "HTTP/1.1 400 Bad Request\r\ncontent-length: 0\r\nconnection: close\r\n\r\n",
        "HTTP/1.1 200 OK\r\ncontent-length: 2\r\nconnection: close\r\n\r\nok",
        "HTTP/1.1 200 OK\r\ncontent-length: 1\r\n\r\nx",
        "not http\r\n\r\n",
    } };
    try fake.start();
    defer fake.stop();
    var client = http.Client.init(testing.allocator, io, .{ .host = "127.0.0.1", .port = fake.port() });
    defer client.deinit();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    try testing.expectEqualStrings("ok", try call(&client, arena.allocator(), "/a", ""));
    try testing.expectEqual(http.Spoken.http1, client.spoken.?);
    // Closed by the server: the next call opens another.
    try testing.expectEqual(null, client.link);
    try testing.expectEqualStrings("x", try call(&client, arena.allocator(), "/a", ""));
    client.drop();
    try testing.expectError(error.BadResponse, call(&client, arena.allocator(), "/a", ""));
}

/// The bytes of a server of HTTP/2: its SETTINGS and then `frames`.
fn http2Script(arena: std.mem.Allocator, frames: []const u8) ![]const u8 {
    var out = std.Io.Writer.Allocating.init(arena);
    try frame.writeSettings(&out.writer, &.{});
    try out.writer.writeAll(frames);
    return out.written();
}

fn statusFrame(arena: std.mem.Allocator, stream: u31) ![]const u8 {
    var block = std.Io.Writer.Allocating.init(arena);

    const hpack = @import("protocol/http2/hpack/hpack.zig");
    try hpack.encode(&block.writer, &.{.{ .name = ":status", .value = "200" }});
    var out = std.Io.Writer.Allocating.init(arena);
    try frame.write(&out.writer, .headers, http2.flags.end_headers | http2.flags.end_stream, stream, block.written());
    return out.written();
}

test "a server of HTTP/2 that leaves after the call, or breaks the protocol" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var goaway = std.Io.Writer.Allocating.init(a);
    try frame.writeGoaway(&goaway.writer, 1, .no_error);
    const leaving = try http2Script(a, try std.mem.concat(a, u8, &.{ goaway.written(), try statusFrame(a, 1) }));
    var push = std.Io.Writer.Allocating.init(a);
    try frame.write(&push.writer, .push_promise, 0, 1, &.{ 0, 0, 0, 2 });
    const broken = try http2Script(a, push.written());
    var bad_settings = std.Io.Writer.Allocating.init(a);
    try frame.writeSettings(&bad_settings.writer, &.{.{ .id = .enable_push, .value = 2 }});
    var fake: Fake = .{ .listener = undefined, .expect = http2.preface.len + 21, .hold_ms = 100, .replies = &.{ leaving, broken, bad_settings.written() } };
    try fake.start();
    defer fake.stop();
    var client = http.Client.init(testing.allocator, io, .{ .host = "127.0.0.1", .port = fake.port() });
    defer client.deinit();
    const reply = try client.send(a, .{ .method = .get, .path = "/" });
    try testing.expectEqual(200, reply.status.code());
    try testing.expectEqual(null, client.link);
    try testing.expectError(error.BadResponse, client.send(a, .{ .method = .get, .path = "/" }));
    client.spoken = null;
    try testing.expectError(error.BadResponse, client.send(a, .{ .method = .get, .path = "/" }));
}

test "a server that cannot be reached, or stops answering, is Unreachable" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // Nothing listens there any more.
    const address: net.IpAddress = .{ .ip4 = .loopback(0) };
    var closed = try address.listen(io, .{});
    const port = closed.socket.address.getPort();
    closed.deinit(io);
    var refused = http.Client.init(testing.allocator, io, .{ .host = "127.0.0.1", .port = port });
    defer refused.deinit();
    try testing.expectError(error.Unreachable, refused.send(a, .{ .method = .get, .path = "/" }));
    var nameless = http.Client.init(testing.allocator, io, .{ .host = "", .port = port });
    defer nameless.deinit();
    try testing.expectError(error.Unreachable, nameless.send(a, .{ .method = .get, .path = "/" }));

    // Accepted, then silent: the handshake and the call of HTTP/1.1 time out.
    var silent: Fake = .{ .listener = undefined, .hold_ms = 400, .replies = &.{ "", "" } };
    try silent.start();
    defer silent.stop();
    var waiting = http.Client.init(testing.allocator, io, .{ .host = "127.0.0.1", .port = silent.port(), .timeout_ms = 100 });
    defer waiting.deinit();
    try testing.expectError(error.Unreachable, waiting.send(a, .{ .method = .get, .path = "/" }));

    // Reset by the server.
    var reset: Fake = .{ .listener = undefined, .replies = &.{null} };
    try reset.start();
    defer reset.stop();
    var dropped = http.Client.init(testing.allocator, io, .{ .host = "127.0.0.1", .port = reset.port(), .protocol = .http1 });
    defer dropped.deinit();
    try testing.expectError(error.Unreachable, dropped.send(a, .{ .method = .get, .path = "/" }));
}

test "a call that writes is not sent again when its reply does not come in time" {
    // The first connection answers once and goes silent; a call sent again would get `y` on the second.
    const ok = "HTTP/1.1 200 OK\r\ncontent-length: 1\r\n\r\n";
    var fake: Fake = .{ .listener = undefined, .hold_ms = 150, .replies = &.{ ok ++ "x", ok ++ "y" } };
    try fake.start();
    defer fake.stop();
    var client = http.Client.init(testing.allocator, io, .{ .host = "127.0.0.1", .port = fake.port(), .protocol = .http1, .timeout_ms = 100 });
    defer client.deinit();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    try testing.expectEqualStrings("x", try call(&client, arena.allocator(), "/a", ""));
    try testing.expectError(error.Unreachable, call(&client, arena.allocator(), "/a", ""));
    // Takes the second connection the fake still waits for.
    const address: net.IpAddress = .{ .ip4 = .loopback(fake.port()) };
    const spare = try address.connect(io, .{ .mode = .stream });
    spare.close(io);
}

test "a body the server does not take times out; one it refuses fails the write" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const body = try a.alloc(u8, 32 * 1024 * 1024);
    @memset(body, 'b');
    var stuck: Fake = .{ .listener = undefined, .hold_ms = 600, .replies = &.{""} };
    try stuck.start();
    defer stuck.stop();
    var slow = http.Client.init(testing.allocator, io, .{ .host = "127.0.0.1", .port = stuck.port(), .protocol = .http1, .timeout_ms = 100 });
    defer slow.deinit();
    try testing.expectError(error.Unreachable, slow.send(a, .{ .method = .post, .path = "/", .body = body }));
    var reset: Fake = .{ .listener = undefined, .replies = &.{null} };
    try reset.start();
    defer reset.stop();
    var refused = http.Client.init(testing.allocator, io, .{ .host = "127.0.0.1", .port = reset.port(), .protocol = .http1 });
    defer refused.deinit();
    try testing.expectError(error.Unreachable, refused.send(a, .{ .method = .post, .path = "/", .body = body }));
}

test "calls the client cannot send, and replies beyond its limits" {
    var running: Running = undefined;
    try running.start(.{ .handler = .{ .call = echo }, .limits = .{ .max_body = 64 * 1024 } });
    defer running.stop();
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_]http.Protocol{ .auto, .http1 }) |protocol| {
        const port = running.server.port();
        var client = http.Client.init(testing.allocator, io, .{ .host = "127.0.0.1", .port = port, .protocol = protocol });
        defer client.deinit();
        try testing.expectError(error.InvalidCall, client.send(a, .{ .method = .get, .path = "nope" }));
        var tight = http.Client.init(testing.allocator, io, .{ .host = "127.0.0.1", .port = port, .protocol = protocol, .limits = .{ .max_body = 2 } });
        defer tight.deinit();
        try testing.expectError(error.BodyTooLarge, call(&tight, a, "/", "abc"));
        var short = http.Client.init(testing.allocator, io, .{ .host = "127.0.0.1", .port = port, .protocol = protocol, .limits = .{ .max_head = 30 } });
        defer short.deinit();
        try testing.expectError(error.HeadTooLarge, call(&short, a, "/", "abc"));
    }
}

test "without memory a call fails cleanly, and the next one works" {
    var running: Running = undefined;
    try running.start(.{ .handler = .{ .call = echo } });
    defer running.stop();
    for ([_]http.Protocol{ .auto, .http1 }) |protocol| {
        var client = http.Client.init(testing.allocator, io, .{ .host = "127.0.0.1", .port = running.server.port(), .protocol = protocol });
        defer client.deinit();
        var index: usize = 0;
        while (true) : (index += 1) {
            var arena = std.heap.ArenaAllocator.init(testing.allocator);
            defer arena.deinit();
            var failing = testing.FailingAllocator.init(arena.allocator(), .{ .fail_index = index });
            const body = call(&client, failing.allocator(), "/", "ok") catch |err| {
                try testing.expectEqual(error.OutOfMemory, err);
                continue;
            };
            try testing.expectEqualStrings("ok", body);
            break;
        }
    }
}

test "the authority of an IPv6 address has brackets" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const clients = @import("protocol/http/client/client.zig");
    try std.testing.expectEqualStrings("api.local:5000", try clients.authorityOf(arena.allocator(), "api.local", 5000));
    try std.testing.expectEqualStrings("[::1]:5000", try clients.authorityOf(arena.allocator(), "::1", 5000));
}
