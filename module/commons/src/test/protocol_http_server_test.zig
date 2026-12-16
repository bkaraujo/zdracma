const std = @import("std");
const server_mod = @import("protocol/http/server.zig");
const message = @import("protocol/http/message.zig");
const workers_mod = @import("protocol/http/workers.zig");
const Workers = workers_mod.Workers;

const Server = server_mod.Server;

fn echo(_: ?*anyopaque, arena: std.mem.Allocator, request: *message.Request) anyerror!message.Response {
    if (std.mem.eql(u8, request.path, "/fail")) return error.Boom;
    var response = message.Response.init(.ok, request.body);
    try response.mediaType(arena, .text_plain);
    return response;
}

fn tag(context: ?*anyopaque, arena: std.mem.Allocator, request: *message.Request, next: server_mod.Next) anyerror!message.Response {
    const deny: *bool = @ptrCast(@alignCast(context));
    if (deny.*) return message.Response.init(.forbidden, "");
    var response = try next.run(arena, request);
    try response.header(arena, "x-filter", "seen");
    return response;
}

fn events(_: ?*anyopaque, chunks: message.Chunked) anyerror!void {
    try chunks.write("data: 1\n\n");
    try chunks.write("");
}

fn streamer(_: ?*anyopaque, _: std.mem.Allocator, _: *message.Request) anyerror!message.Response {
    return message.Response.stream(events, null);
}

fn exchange(server: *Server, text: []const u8, out: *std.Io.Writer.Allocating) !bool {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var reader = std.Io.Reader.fixed(text);
    return server.exchange(arena.allocator(), &reader, &out.writer);
}

fn contains(haystack: []const u8, needle: []const u8) !void {
    try std.testing.expect(std.mem.find(u8, haystack, needle) != null);
}

test "the response is sized, carries the request id and keeps the connection" {
    var server = Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo } });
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
    var server = Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo } });
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();
    try std.testing.expect(!try exchange(&server, "HEAD /e HTTP/1.1\r\nConnection: Close\r\n\r\n", &out));
    try contains(out.written(), "connection: close\r\n");
    try std.testing.expect(std.mem.endsWith(u8, out.written(), "content-length: 0\r\n\r\n"));
}

test "filters wrap the handler, in order, and may stop the chain" {
    var deny = false;
    const filters = [_]server_mod.Filter{.{ .context = &deny, .call = tag }};
    var server = Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo }, .filters = &filters });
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
    var server = Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo } });
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();
    _ = try exchange(&server, "GET /fail HTTP/1.1\r\n\r\n", &out);
    try contains(out.written(), "HTTP/1.1 500 Internal Server Error\r\n");
    try std.testing.expect(std.mem.find(u8, out.written(), "Boom") == null);
}

test "a request that does not parse is answered, or dropped when there is no one to answer" {
    var server = Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo } });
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
    var server = Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = streamer } });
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

    const writer = @import("protocol/http/writer.zig");
    try writer.writeResponse(&out.writer, &message.Response.noContent(), true, false);
    try std.testing.expect(std.mem.find(u8, out.written(), "content-length") == null);
}

test "a connection serves requests until the peer is gone" {
    var server = Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo } });
    var reader = std.Io.Reader.fixed("GET /a HTTP/1.1\r\n\r\nGET /b HTTP/1.1\r\n\r\n");
    var out = std.Io.Writer.Allocating.init(std.testing.allocator);
    defer out.deinit();
    server.connection(&reader, &out.writer);
    try std.testing.expectEqual(2, std.mem.count(u8, out.written(), "HTTP/1.1 200 OK"));
}

test "a connection ends when the response cannot be written" {
    var server = Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo } });
    var reader = std.Io.Reader.fixed("GET /a HTTP/1.1\r\n\r\nGET /b HTTP/1.1\r\n\r\n");
    var small: [8]u8 = undefined;
    var out = std.Io.Writer.fixed(&small);
    server.connection(&reader, &out);
}

test "only a cancellation ends the accept loop" {
    try std.testing.expectError(error.Canceled, server_mod.keepAccepting(error.Canceled));
    try server_mod.keepAccepting(error.NetworkDown);
}

test "it serves over a real socket, and stops" {
    var server = Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo } });
    try server.start(0);
    defer server.stop();
    try std.testing.expect(server.port() != 0);

    const address: std.Io.net.IpAddress = .{ .ip4 = .loopback(server.port()) };
    const stream = try address.connect(std.testing.io, .{ .mode = .stream });
    defer stream.close(std.testing.io);
    var in_buffer: [1024]u8 = undefined;
    var out_buffer: [256]u8 = undefined;
    var reader = stream.reader(std.testing.io, &in_buffer);
    var out = stream.writer(std.testing.io, &out_buffer);
    try out.interface.writeAll("POST /x HTTP/1.1\r\nContent-Length: 3\r\nConnection: close\r\n\r\nabc");
    try out.interface.flush();
    var all: [512]u8 = undefined;
    const size = try reader.interface.readSliceShort(&all);
    try contains(all[0..size], "HTTP/1.1 200 OK\r\n");
    try contains(all[0..size], "\r\n\r\nabc");
}

fn connect(port: u16) !std.Io.net.Stream {
    const address: std.Io.net.IpAddress = .{ .ip4 = .loopback(port) };
    return address.connect(std.testing.io, .{ .mode = .stream });
}

/// Bytes received until the other side closes.
fn drain(stream: std.Io.net.Stream) !usize {
    var buffer: [256]u8 = undefined;
    var reader = stream.reader(std.testing.io, &buffer);
    var all: [256]u8 = undefined;
    return reader.interface.readSliceShort(&all);
}

test "a silent connection is closed after the keep-alive timeout" {
    var server = Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo }, .keep_alive_timeout_ms = 20 });
    try server.start(0);
    defer server.stop();
    const stream = try connect(server.port());
    defer stream.close(std.testing.io);
    try std.testing.expectEqual(0, try drain(stream));
}

test "stop hangs up the served, queued and waiting connections" {
    const limits: workers_mod.Limits = .{ .min_idle = 0, .max_size = 1, .queue_size = 1 };
    var server = Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo }, .pool = limits });
    try server.start(0);
    var streams: [3]std.Io.net.Stream = undefined;
    for (&streams) |*stream| stream.* = try connect(server.port());
    defer for (streams) |stream| stream.close(std.testing.io);
    sleepMs(30);
    server.stop();
}

fn sleepMs(ms: u32) void {
    std.Io.sleep(std.testing.io, .fromMilliseconds(ms), .awake) catch {};
}

/// A job that holds every connection until the gate opens.
const Gate = struct {
    open: std.Io.Event = .unset,

    fn job(self: *Gate) workers_mod.Job {
        return .{ .context = self, .serve = hold };
    }

    fn hold(context: *anyopaque, _: std.Io.net.Stream) void {
        const self: *Gate = @ptrCast(@alignCast(context));
        self.open.waitUncancelable(std.testing.io);
    }
};

/// Pushes one accepted connection per element; the client ends stay in `clients`, for the caller to close.
fn pushSome(hands: *Workers, listener: *std.Io.net.Server, clients: []std.Io.net.Stream) !void {
    for (clients) |*client| {
        client.* = try connect(listener.socket.address.getPort());
        try std.testing.expect(hands.push(try listener.accept(std.testing.io)));
    }
}

fn listen() !std.Io.net.Server {
    const address: std.Io.net.IpAddress = .{ .ip4 = .loopback(0) };
    return address.listen(std.testing.io, .{ .reuse_address = true });
}

test "workers grow up to max_size and go back to min_idle" {
    var listener = try listen();
    defer listener.deinit(std.testing.io);
    var gate = Gate{};
    const limits: workers_mod.Limits = .{ .min_idle = 1, .max_size = 3, .idle_timeout_ms = 20 };
    var hands = try Workers.init(std.testing.allocator, std.testing.io, gate.job(), limits);
    defer hands.deinit();
    try hands.prestart();
    try std.testing.expectEqual(1, hands.size());

    var clients: [4]std.Io.net.Stream = undefined;
    try pushSome(&hands, &listener, &clients);
    defer for (clients) |client| client.close(std.testing.io);
    try std.testing.expectEqual(3, hands.size());
    gate.open.set(std.testing.io);
    sleepMs(200);
    try std.testing.expectEqual(1, hands.size());

    var more: [3]std.Io.net.Stream = undefined;
    try pushSome(&hands, &listener, &more);
    defer for (more) |client| client.close(std.testing.io);
    for (more) |client| try std.testing.expectEqual(0, try drain(client));
}

test "without an idle timeout the workers stay" {
    var listener = try listen();
    defer listener.deinit(std.testing.io);
    var gate = Gate{};
    gate.open.set(std.testing.io);
    const limits: workers_mod.Limits = .{ .min_idle = 0, .max_size = 2, .idle_timeout_ms = 0 };
    var hands = try Workers.init(std.testing.allocator, std.testing.io, gate.job(), limits);
    defer hands.deinit();
    var clients: [1]std.Io.net.Stream = undefined;
    try pushSome(&hands, &listener, &clients);
    defer clients[0].close(std.testing.io);
    try std.testing.expectEqual(0, try drain(clients[0]));
    sleepMs(30);
    try std.testing.expectEqual(1, hands.size());
}

test "a server that never started stops without a socket, its port is zero" {
    var server = Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = echo } });
    try std.testing.expectEqual(0, server.port());
    server.stop();
}
