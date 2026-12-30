const std = @import("std");
const io = std.testing.io;

const reactor_module = @import("concurrency/reactor.zig");
const thread_pool = @import("concurrency/thread_pool.zig");
const http = @import("protocol/http.zig");

fn echo(_: ?*anyopaque, arena: std.mem.Allocator, request: *http.Request) anyerror!http.Response {
    if (std.mem.eql(u8, request.path, "/fail")) return error.Boom;
    var response = http.Response.init(.ok, request.body);
    try response.mediaType(arena, .text_plain);
    return response;
}

fn tag(context: ?*anyopaque, arena: std.mem.Allocator, request: *http.Request, next: http.Next) anyerror!http.Response {
    const deny: *bool = @ptrCast(@alignCast(context));
    if (deny.*) return http.Response.init(.forbidden, "");
    var response = try next.run(arena, request);
    try response.header(arena, "x-filter", "seen");
    return response;
}

fn events(_: ?*anyopaque, chunks: http.Chunked) anyerror!void {
    try chunks.write("data: 1\n\n");
    try chunks.write("");
}

fn streamer(_: ?*anyopaque, _: std.mem.Allocator, _: *http.Request) anyerror!http.Response {
    return http.Response.stream(events, null);
}

fn exchange(server: *http.Server, text: []const u8, out: *std.Io.Writer.Allocating) !bool {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var reader = std.Io.Reader.fixed(text);
    return server.exchange(arena.allocator(), &reader, &out.writer);
}

fn contains(haystack: []const u8, needle: []const u8) !void {
    try std.testing.expect(std.mem.find(u8, haystack, needle) != null);
}

test "the response is sized, carries the request id and keeps the connection" {
    var server = http.Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo } });
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();
    try std.testing.expect(try exchange(&server, "POST /e HTTP/1.1\r\nContent-Length: 2\r\n\r\nhi", &out));
    try contains(out.written(), "HTTP/1.1 200 OK\r\n");
    try contains(out.written(), "content-type: text/plain; charset=UTF-8\r\n");
    try contains(out.written(), "x-request-id: ");
    try contains(out.written(), "connection: keep-alive\r\n");
    try contains(out.written(), "content-length: 2\r\n\r\nhi");
}

test "Connection: close ends it; HEAD sends no body" {
    var server = http.Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo } });
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();
    try std.testing.expect(!try exchange(&server, "HEAD /e HTTP/1.1\r\nConnection: Close\r\n\r\n", &out));
    try contains(out.written(), "connection: close\r\n");
    try std.testing.expect(std.mem.endsWith(u8, out.written(), "content-length: 0\r\n\r\n"));
}

test "filters wrap the handler, in order, and may stop the chain" {
    var deny = false;
    const filters = [_]http.Filter{.{ .context = &deny, .call = tag }};
    var server = http.Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo }, .filters = &filters });
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();
    _ = try exchange(&server, "GET / HTTP/1.1\r\n\r\n", &out);
    try contains(out.written(), "x-filter: seen\r\n");
    deny = true;
    var blocked = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer blocked.deinit();
    _ = try exchange(&server, "GET / HTTP/1.1\r\n\r\n", &blocked);
    try contains(blocked.written(), "HTTP/1.1 403 Forbidden\r\n");
}

test "a failing handler is a 500 without detail, or whatever on_failure says" {
    var server = http.Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo } });
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();
    _ = try exchange(&server, "GET /fail HTTP/1.1\r\n\r\n", &out);
    try contains(out.written(), "HTTP/1.1 500 Internal Server Error\r\n");
    try std.testing.expect(std.mem.find(u8, out.written(), "Boom") == null);
}

test "a request that does not parse is answered, or dropped when there is no one to answer" {
    var server = http.Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo } });
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();
    try std.testing.expect(!try exchange(&server, "TRACE / HTTP/1.1\r\n\r\n", &out));
    try contains(out.written(), "HTTP/1.1 405 Method Not Allowed\r\n");
    var silent = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer silent.deinit();
    try std.testing.expect(!try exchange(&server, "", &silent));
    try std.testing.expectEqual(0, silent.written().len);
}

test "a streamed body goes out in chunks; HEAD gets none" {
    var server = http.Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = streamer } });
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();
    _ = try exchange(&server, "GET / HTTP/1.1\r\n\r\n", &out);
    try contains(out.written(), "transfer-encoding: chunked\r\n\r\n9\r\ndata: 1\n\n\r\n0\r\n\r\n");
    var head = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer head.deinit();
    _ = try exchange(&server, "HEAD / HTTP/1.1\r\n\r\n", &head);
    try std.testing.expect(std.mem.endsWith(u8, head.written(), "transfer-encoding: chunked\r\n\r\n"));
}

test "statuses without a body carry no length" {
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();

    const writer = @import("protocol/http/server/writer.zig");
    try writer.writeResponse(&out.writer, &http.Response.noContent(), true, false);
    try std.testing.expect(std.mem.find(u8, out.written(), "content-length") == null);
}

test "a connection serves requests until the peer is gone" {
    var server = http.Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo } });
    var reader = std.Io.Reader.fixed("GET /a HTTP/1.1\r\n\r\nGET /b HTTP/1.1\r\n\r\n");
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();
    server.connection(&reader, &out.writer);
    try std.testing.expectEqual(2, std.mem.count(u8, out.written(), "HTTP/1.1 200 OK"));
}

test "a connection ends when the response cannot be written" {
    var server = http.Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo } });
    var reader = std.Io.Reader.fixed("GET /a HTTP/1.1\r\n\r\nGET /b HTTP/1.1\r\n\r\n");
    var small: [8]u8 = undefined;
    var out = std.Io.Writer.fixed(&small);
    server.connection(&reader, &out);
}

/// The threads and the reactor a running server needs.
const Fixture = struct {
    pool: thread_pool.ThreadPool,
    reactor: reactor_module.Reactor,

    fn init(self: *Fixture, slots: u32) !void {
        self.pool = try thread_pool.ThreadPool.init(std.testing.allocator, io, .{ .size = 2 });
        self.reactor = try reactor_module.Reactor.init(std.testing.allocator, io, &self.pool, .{ .slots = slots });
        try self.pool.start();
        try self.reactor.start();
    }

    fn deinit(self: *Fixture) void {
        self.reactor.deinit();
        self.pool.deinit();
    }
};

fn sleepMs(ms: u32) void {
    std.Io.sleep(io, .fromMilliseconds(ms), .awake) catch {};
}

fn connect(port: u16) !std.Io.net.Stream {
    const address: std.Io.net.IpAddress = .{ .ip4 = .loopback(port) };
    return address.connect(io, .{ .mode = .stream });
}

fn send(stream: std.Io.net.Stream, text: []const u8) !void {
    var buffer: [256]u8 = undefined;
    var out = stream.writer(io, &buffer);
    try out.interface.writeAll(text);
    try out.interface.flush();
}

/// Bytes received until the other side closes.
fn drain(stream: std.Io.net.Stream, into: []u8) !usize {
    var buffer: [256]u8 = undefined;
    var reader = stream.reader(io, &buffer);
    return reader.interface.readSliceShort(into);
}

/// Reads until `count` responses have arrived.
fn responses(stream: std.Io.net.Stream, count: usize) !void {
    var buffer: [1024]u8 = undefined;
    var reader = stream.reader(io, &buffer);
    var all: [4096]u8 = undefined;
    var size: usize = 0;
    while (std.mem.count(u8, all[0..size], "HTTP/1.1 200 OK") < count) {
        size += try reader.interface.readSliceShort(all[size .. size + 1]);
    }
}

test "it serves over a real socket, keeps the connection, takes pipelined requests, and stops" {
    var fixture: Fixture = undefined;
    try fixture.init(16);
    defer fixture.deinit();
    var server = http.Server.init(std.testing.allocator, io, .{ .handler = .{ .call = echo } });
    try server.start(0, &fixture.reactor);
    defer server.stop();
    try std.testing.expect(server.port() != 0);

    const stream = try connect(server.port());
    defer stream.close(io);
    try send(stream, "GET /a HTTP/1.1\r\n\r\n");
    try responses(stream, 1);
    try send(stream, "GET /b HTTP/1.1\r\n\r\nGET /c HTTP/1.1\r\n\r\n");
    try responses(stream, 2);
    try send(stream, "POST /x HTTP/1.1\r\nContent-Length: 3\r\nConnection: close\r\n\r\nabc");
    var all: [512]u8 = undefined;
    const size = try drain(stream, &all);
    try contains(all[0..size], "HTTP/1.1 200 OK\r\n");
    try contains(all[0..size], "\r\n\r\nabc");
}

test "it listens on the address of the config, and refuses one that is not an IP" {
    var fixture: Fixture = undefined;
    try fixture.init(16);
    defer fixture.deinit();
    var every = http.Server.init(std.testing.allocator, io, .{ .handler = .{ .call = echo }, .address = "0.0.0.0" });
    try every.start(0, &fixture.reactor);
    defer every.stop();
    const stream = try connect(every.port());
    defer stream.close(io);
    try send(stream, "GET /a HTTP/1.1\r\nConnection: close\r\n\r\n");
    var all: [512]u8 = undefined;
    try contains(all[0..try drain(stream, &all)], "HTTP/1.1 200 OK\r\n");

    var wrong = http.Server.init(std.testing.allocator, io, .{ .handler = .{ .call = echo }, .address = "localhost" });
    try std.testing.expectError(error.ParseFailed, wrong.start(0, &fixture.reactor));
}

test "a silent connection is closed after the keep-alive timeout, a stalled request after the request timeout" {
    var fixture: Fixture = undefined;
    try fixture.init(16);
    defer fixture.deinit();
    const config: http.ServerConfig = .{ .handler = .{ .call = echo }, .keep_alive_timeout_ms = 20, .request_timeout_ms = 20 };
    var server = http.Server.init(std.testing.allocator, io, config);
    try server.start(0, &fixture.reactor);
    defer server.stop();
    var all: [256]u8 = undefined;
    const silent = try connect(server.port());
    defer silent.close(io);
    try std.testing.expectEqual(0, try drain(silent, &all));
    const stalled = try connect(server.port());
    defer stalled.close(io);
    try send(stalled, "GET / HTTP/1.1\r\nHost:");
    _ = try drain(stalled, &all);
}

test "past max_connections a client waits until a connection closes" {
    var fixture: Fixture = undefined;
    try fixture.init(16);
    defer fixture.deinit();
    var server = http.Server.init(std.testing.allocator, io, .{ .handler = .{ .call = echo }, .max_connections = 1 });
    try server.start(0, &fixture.reactor);
    defer server.stop();
    const first = try connect(server.port());
    sleepMs(10);
    const second = try connect(server.port());
    defer second.close(io);
    try send(second, "GET / HTTP/1.1\r\nConnection: close\r\n\r\n");
    sleepMs(40);
    first.close(io);
    var all: [256]u8 = undefined;
    try contains(all[0..try drain(second, &all)], "HTTP/1.1 200 OK\r\n");
}

test "a refused accept is tried again" {
    var fixture: Fixture = undefined;
    try fixture.init(16);
    defer fixture.deinit();
    var server = http.Server.init(std.testing.allocator, io, .{ .handler = .{ .call = echo } });
    try server.start(0, &fixture.reactor);
    defer server.stop();

    const logger = @import("logger.zig");
    const memory_channel = @import("logger/memory_channel.zig");
    var sink = memory_channel.MemoryChannel.init(std.testing.allocator);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    defer logger.deinit();
    const before = try std.posix.getrlimit(.NOFILE);
    // The limit drops before the connection exists: its socket takes the last descriptor left, so the server's accept
    // is refused whenever it runs, and not only if it runs late.
    const probe = std.os.linux.dup(0);
    _ = std.os.linux.close(@intCast(probe));
    try std.posix.setrlimit(.NOFILE, .{ .cur = probe + 1, .max = before.max });
    const stream = connect(server.port()) catch |err| {
        try std.posix.setrlimit(.NOFILE, before);
        return err;
    };
    defer stream.close(io);
    try send(stream, "GET / HTTP/1.1\r\nConnection: close\r\n\r\n");
    sleepMs(50);
    try std.posix.setrlimit(.NOFILE, before);
    var all: [256]u8 = undefined;
    try contains(all[0..try drain(stream, &all)], "HTTP/1.1 200 OK\r\n");
    // Several tries, one line.
    try std.testing.expectEqual(1, sink.count());
    try contains(sink.line(0), "cannot accept connections");
}

/// A handler that takes every slot left in the reactor, so the connection cannot be parked again, nor the listener.
const Hog = struct {
    reactor: *reactor_module.Reactor,
    waits: [4]reactor_module.Wait = @splat(.{ .task = .{ .run = idle } }),

    fn call(context: ?*anyopaque, _: std.mem.Allocator, _: *http.Request) anyerror!http.Response {
        const self: *Hog = @ptrCast(@alignCast(context.?));
        for (&self.waits) |*wait| self.reactor.park(wait, null, 60_000) catch break;
        return http.Response.init(.ok, "");
    }

    fn idle(_: *thread_pool.Task) void {}
};

test "with no room in the reactor the connection closes, and the listener stops" {
    var fixture: Fixture = undefined;
    try fixture.init(3);
    defer fixture.deinit();
    var hog = Hog{ .reactor = &fixture.reactor };
    var server = http.Server.init(std.testing.allocator, io, .{ .handler = .{ .context = &hog, .call = Hog.call } });
    try server.start(0, &fixture.reactor);
    defer server.stop();
    const stream = try connect(server.port());
    defer stream.close(io);
    try send(stream, "GET / HTTP/1.1\r\n\r\n");
    var all: [256]u8 = undefined;
    try contains(all[0..try drain(stream, &all)], "HTTP/1.1 200 OK\r\n");
    const late = try connect(server.port());
    defer late.close(io);
    sleepMs(20);
}

/// A handler that stops the server while answering, or holds the request until its gate opens.
const Stopper = struct {
    server: *http.Server = undefined,
    gate: std.Io.Event = .unset,
    hold: bool = false,

    fn call(context: ?*anyopaque, _: std.mem.Allocator, _: *http.Request) anyerror!http.Response {
        const self: *Stopper = @ptrCast(@alignCast(context.?));
        if (self.hold) self.gate.waitUncancelable(io) else self.server.stopping.store(true, .seq_cst);
        return http.Response.init(.ok, "");
    }

    fn open(self: *Stopper) void {
        sleepMs(30);
        self.gate.set(io);
    }
};

test "a connection parked again as the server stops is closed" {
    var fixture: Fixture = undefined;
    try fixture.init(16);
    defer fixture.deinit();
    var stopper = Stopper{};
    var server = http.Server.init(std.testing.allocator, io, .{ .handler = .{ .context = &stopper, .call = Stopper.call } });
    stopper.server = &server;
    try server.start(0, &fixture.reactor);
    defer server.stop();
    const stream = try connect(server.port());
    defer stream.close(io);
    try send(stream, "GET / HTTP/1.1\r\n\r\n");
    var all: [256]u8 = undefined;
    try contains(all[0..try drain(stream, &all)], "HTTP/1.1 200 OK\r\n");
}

test "stop closes the waiting connections and waits, warning, for the one being served" {
    var fixture: Fixture = undefined;
    try fixture.init(16);
    defer fixture.deinit();
    var stopper = Stopper{ .hold = true };
    const config: http.ServerConfig = .{ .handler = .{ .context = &stopper, .call = Stopper.call }, .report_ms = 5 };
    var server = http.Server.init(std.testing.allocator, io, config);
    try server.start(0, &fixture.reactor);
    const waiting = try connect(server.port());
    defer waiting.close(io);
    const served = try connect(server.port());
    defer served.close(io);
    try send(served, "GET / HTTP/1.1\r\n\r\n");
    sleepMs(20);
    const opener = try std.Thread.spawn(.{}, Stopper.open, .{&stopper});
    server.stop();
    opener.join();
    var all: [256]u8 = undefined;
    try std.testing.expectEqual(0, try drain(waiting, &all));
}

test "a server that never started stops without a socket, its port is zero" {
    var server = http.Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo } });
    try std.testing.expectEqual(0, server.port());
    server.stop();
}

fn h2Request(out: *std.Io.Writer) !void {
    const frame = @import("protocol/http2/wire/frame.zig");
    const hpack = @import("protocol/http2/hpack/hpack.zig");
    const types = @import("protocol/http2/wire/types.zig");

    var block: [64]u8 = undefined;
    var fields = std.Io.Writer.fixed(&block);
    try hpack.encode(&fields, &.{
        .{ .name = ":method", .value = "POST" }, .{ .name = ":scheme", .value = "http" }, .{ .name = ":path", .value = "/h2" },
    });
    try out.writeAll(types.preface);
    try frame.writeSettings(out, &.{});
    try frame.write(out, .headers, types.flags.end_headers, 1, fields.buffered());
    try frame.write(out, .data, types.flags.end_stream, 1, "two");
}

test "a connection that opens with the preface of HTTP/2 is served as HTTP/2, and idle it is told GOAWAY" {
    const frame = @import("protocol/http2/wire/frame.zig");
    const FrameType = @import("protocol/http2/wire/types.zig").FrameType;

    var fixture: Fixture = undefined;
    try fixture.init(16);
    defer fixture.deinit();
    var server = http.Server.init(std.testing.allocator, io, .{ .handler = .{ .call = echo }, .keep_alive_timeout_ms = 50 });
    try server.start(0, &fixture.reactor);
    defer server.stop();
    const stream = try connect(server.port());
    defer stream.close(io);
    var request: [256]u8 = undefined;
    var out = std.Io.Writer.fixed(&request);
    try h2Request(&out);
    try send(stream, out.buffered());
    var all: [1024]u8 = undefined;
    const size = try drain(stream, &all);
    var reader = std.Io.Reader.fixed(all[0..size]);
    var kinds: [8]FrameType = undefined;
    var count: usize = 0;
    var body: []const u8 = "";
    while (reader.bufferedLen() > 0 and count < kinds.len) : (count += 1) {
        const header = try frame.readHeader(&reader);
        const payload = try reader.take(header.length);
        kinds[count] = header.kind;
        if (header.kind == .data) body = payload;
    }
    try std.testing.expectEqualSlices(FrameType, &.{ .settings, .settings, .window_update, .headers, .data, .goaway }, kinds[0..count]);
    try std.testing.expectEqualStrings("two", body);
}

test "a connection that stops in the middle of the preface is closed" {
    var fixture: Fixture = undefined;
    try fixture.init(16);
    defer fixture.deinit();
    var server = http.Server.init(std.testing.allocator, io, .{ .handler = .{ .call = echo } });
    try server.start(0, &fixture.reactor);
    defer server.stop();
    const stream = try connect(server.port());
    try send(stream, "PRI * HTTP/2");
    stream.close(io);
    const again = try connect(server.port());
    defer again.close(io);
    try send(again, "GET / HTTP/1.1\r\n\r\n");
    try responses(again, 1);
}

test "an HTTP/2 client that says GOAWAY has its connection closed" {
    const frame = @import("protocol/http2/wire/frame.zig");

    var fixture: Fixture = undefined;
    try fixture.init(16);
    defer fixture.deinit();
    var server = http.Server.init(std.testing.allocator, io, .{ .handler = .{ .call = echo } });
    try server.start(0, &fixture.reactor);
    defer server.stop();
    const stream = try connect(server.port());
    defer stream.close(io);
    var request: [64]u8 = undefined;
    var out = std.Io.Writer.fixed(&request);
    try out.writeAll(@import("protocol/http2.zig").preface);
    try frame.writeGoaway(&out, 0, .no_error);
    try send(stream, out.buffered());
    var all: [256]u8 = undefined;
    const size = try drain(stream, &all);
    // The server's SETTINGS, then its GOAWAY.
    try std.testing.expectEqual(@as(usize, 9 + 24 + 9 + 8), size);
}

test "a connection with much in a row gives the thread to the others and goes on, in HTTP/1.1 and in HTTP/2" {
    const frame = @import("protocol/http2/wire/frame.zig");

    var fixture: Fixture = undefined;
    try fixture.init(16);
    defer fixture.deinit();
    var server = http.Server.init(std.testing.allocator, io, .{ .handler = .{ .call = echo } });
    try server.start(0, &fixture.reactor);
    defer server.stop();
    const many = 200;
    var text: [8000]u8 = undefined;
    var all: [64 * 1024]u8 = undefined;
    {
        const stream = try connect(server.port());
        defer stream.close(io);
        var out = std.Io.Writer.fixed(&text);
        for (0..many) |_| try out.writeAll("GET / HTTP/1.1\r\n\r\n");
        try out.writeAll("GET / HTTP/1.1\r\nConnection: close\r\n\r\n");
        try send(stream, out.buffered());
        const size = try drain(stream, &all);
        try std.testing.expectEqual(many + 1, std.mem.count(u8, all[0..size], "HTTP/1.1 200 OK"));
    }
    const stream = try connect(server.port());
    defer stream.close(io);
    var out = std.Io.Writer.fixed(&text);
    try out.writeAll(@import("protocol/http2.zig").preface);
    for (0..many) |_| try frame.write(&out, .ping, 0, 0, "12345678");
    try frame.writeGoaway(&out, 0, .no_error);
    try send(stream, out.buffered());
    const size = try drain(stream, &all);
    try std.testing.expectEqual(many, std.mem.count(u8, all[0..size], "12345678"));
}
