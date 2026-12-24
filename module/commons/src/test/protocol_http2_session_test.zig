// file_length: 700
const std = @import("std");
const testing = std.testing;
const Allocator = std.mem.Allocator;
const Writer = std.Io.Writer;

const frame = @import("protocol/http2/frame.zig");
const hpack = @import("protocol/http2/hpack.zig");
const sessions = @import("protocol/http2/session.zig");
const Session = sessions.Session;
const message = @import("protocol/http/message.zig");

fn chunks(_: ?*anyopaque, out: message.Chunked) anyerror!void {
    try out.write("one,");
    try out.write("two");
}

fn broken(_: ?*anyopaque, _: message.Chunked) anyerror!void {
    return error.Boom;
}

fn starved(_: ?*anyopaque, _: message.Chunked) anyerror!void {
    return error.OutOfMemory;
}

/// The handler of the tests: by path, a stream, a failing stream, a huge field, a big body, no content; else echo.
fn respond(_: ?*anyopaque, arena: Allocator, request: *message.Request) message.Response {
    const path = request.path;
    if (std.mem.eql(u8, path, "/stream")) return message.Response.stream(chunks, null);
    if (std.mem.eql(u8, path, "/broken")) return message.Response.stream(broken, null);
    if (std.mem.eql(u8, path, "/starved")) return message.Response.stream(starved, null);
    if (std.mem.eql(u8, path, "/none")) return message.Response.noContent();
    if (std.mem.eql(u8, path, "/big")) {
        const body = arena.alloc(u8, 100_000) catch return message.Response.init(.internal_server_error, "");
        @memset(body, 'b');
        return message.Response.init(.ok, body);
    }
    var response = message.Response.init(.ok, request.body);
    if (std.mem.eql(u8, path, "/huge")) {
        const value = arena.alloc(u8, 20_000) catch return message.Response.init(.internal_server_error, "");
        @memset(value, 'X');
        response.header(arena, "x-huge", value) catch {};
    }
    return response;
}

const handler: sessions.Respond = .{ .call = respond };

/// What a client writes.
const Client = struct {
    out: Writer.Allocating,

    fn init() Client {
        return .{ .out = .init(testing.allocator) };
    }

    fn deinit(self: *Client) void {
        self.out.deinit();
    }

    fn raw(self: *Client, kind: frame.Type, flags: u8, stream: u31, payload: []const u8) !void {
        try frame.write(&self.out.writer, kind, flags, stream, payload);
    }

    /// A request to `path`, its header block in one HEADERS frame.
    fn request(self: *Client, stream: u31, method: []const u8, path: []const u8, flags: u8) !void {
        var block = Writer.Allocating.init(testing.allocator);
        defer block.deinit();
        try hpack.encode(&block.writer, &.{
            .{ .name = ":method", .value = method }, .{ .name = ":scheme", .value = "http" },
            .{ .name = ":path", .value = path },     .{ .name = ":authority", .value = "test" },
        });
        try self.raw(.headers, flags | frame.flags.end_headers, stream, block.written());
    }

    /// A POST to `/e` with a field too large for the first chunks of an arena.
    fn heavy(self: *Client, stream: u31) !void {
        const value: [3000]u8 = @splat('X');
        var block = Writer.Allocating.init(testing.allocator);
        defer block.deinit();
        try hpack.encode(&block.writer, &.{
            .{ .name = ":method", .value = "POST" }, .{ .name = ":scheme", .value = "http" },
            .{ .name = ":path", .value = "/e" },     .{ .name = "x-heavy", .value = &value },
        });
        try self.raw(.headers, frame.flags.end_headers | frame.flags.end_stream, stream, block.written());
    }

    fn get(self: *Client, stream: u31, path: []const u8) !void {
        try self.request(stream, "GET", path, frame.flags.end_stream);
    }

    fn settings(self: *Client, values: []const frame.Setting) !void {
        try frame.writeSettings(&self.out.writer, values);
    }

    fn window(self: *Client, stream: u31, increment: u31) !void {
        try frame.writeWindowUpdate(&self.out.writer, stream, increment);
    }

    fn bytes(self: *Client) []const u8 {
        return self.out.written();
    }
};

const Seen = struct { header: frame.Header, payload: []const u8 };

/// The server's side of a test: the session, what it wrote, and the frames that makes.
const Server = struct {
    session: Session,
    out: Writer.Allocating,
    arena: std.heap.ArenaAllocator,

    fn init(config: sessions.Config) Server {
        return .{
            .session = .init(testing.allocator, config, handler),
            .out = .init(testing.allocator),
            .arena = .init(testing.allocator),
        };
    }

    fn deinit(self: *Server) void {
        self.session.deinit();
        self.out.deinit();
        self.arena.deinit();
    }

    /// Steps through `input`; false when the session ended the connection.
    fn feed(self: *Server, input: []const u8) bool {
        var reader = std.Io.Reader.fixed(input);
        while (reader.bufferedLen() > 0) {
            if (!self.session.step(&reader, &self.out.writer)) return false;
        }
        return true;
    }

    fn frames(self: *Server) ![]const Seen {
        var reader = std.Io.Reader.fixed(self.out.written());
        var list: std.ArrayList(Seen) = .empty;
        while (reader.bufferedLen() > 0) {
            const header = try frame.readHeader(&reader);
            try list.append(self.arena.allocator(), .{ .header = header, .payload = try reader.take(header.length) });
        }
        return list.items;
    }

    /// The first frame of `kind` on `stream`.
    fn first(self: *Server, kind: frame.Type, stream: u31) !?Seen {
        for (try self.frames()) |seen| {
            if (seen.header.kind == kind and seen.header.stream == stream) return seen;
        }
        return null;
    }

    /// The fields of the answer on `stream`, from its HEADERS and CONTINUATION frames.
    fn fieldsOf(self: *Server, stream: u31) ![]const hpack.Field {
        var block: std.ArrayList(u8) = .empty;
        for (try self.frames()) |seen| {
            if (seen.header.stream != stream) continue;
            if (seen.header.kind == .headers or seen.header.kind == .continuation) try block.appendSlice(self.arena.allocator(), seen.payload);
        }
        var decoder: hpack.Decoder = .init(testing.allocator, 4096);
        defer decoder.deinit();
        return decoder.decode(self.arena.allocator(), block.items, 1 << 20);
    }

    fn status(self: *Server, stream: u31) ![]const u8 {
        return (try self.fieldsOf(stream))[0].value;
    }

    /// The DATA of `stream`, joined.
    fn body(self: *Server, stream: u31) ![]const u8 {
        var joined: std.ArrayList(u8) = .empty;
        for (try self.frames()) |seen| {
            if (seen.header.kind == .data and seen.header.stream == stream) try joined.appendSlice(self.arena.allocator(), seen.payload);
        }
        return joined.items;
    }

    fn goaway(self: *Server) !?frame.ErrorCode {
        const seen = try self.first(.goaway, 0) orelse return null;
        return @fromBackingInt(@intCast(std.mem.readInt(u32, seen.payload[4..8], .big)));
    }

    fn resetOf(self: *Server, stream: u31) !?frame.ErrorCode {
        const seen = try self.first(.rst_stream, stream) orelse return null;
        return @fromBackingInt(@intCast(std.mem.readInt(u32, seen.payload[0..4], .big)));
    }
};

fn expectGoaway(input: []const u8, code: frame.ErrorCode) !void {
    var server = Server.init(.{});
    defer server.deinit();
    try testing.expect(!server.feed(input));
    try testing.expectEqual(code, (try server.goaway()).?);
}

test "the server's settings open the connection" {
    var server = Server.init(.{ .max_concurrent_streams = 7 });
    defer server.deinit();
    try server.session.open(&server.out.writer);
    const seen = (try server.first(.settings, 0)).?;
    var settings: frame.Settings = .{};
    try settings.apply(seen.payload);
    try testing.expectEqual(@as(u32, 7), settings.max_concurrent_streams);
    try testing.expect(!settings.enable_push);
}

test "a GET is answered with its fields and body; streams are answered in turn" {
    var client = Client.init();
    defer client.deinit();
    try client.settings(&.{});
    try client.get(1, "/stream");
    try client.get(3, "/none");
    try client.request(5, "HEAD", "/x", frame.flags.end_stream);
    var server = Server.init(.{});
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    try testing.expect((try server.first(.settings, 0)).?.header.has(frame.flags.ack));
    try testing.expectEqualStrings("200", try server.status(1));
    try testing.expectEqualStrings("one,two", try server.body(1));
    try testing.expectEqualStrings("204", try server.status(3));
    try testing.expect((try server.first(.headers, 3)).?.header.has(frame.flags.end_stream));
    try testing.expectEqualStrings("0", (try server.fieldsOf(5))[1].value);
    try testing.expectEqual(@as(usize, 0), (try server.body(5)).len);
    try testing.expectEqual(@as(usize, 0), server.session.streams.items.len);
}

test "a POST body arrives in DATA frames, padded or not, and the windows come back" {
    var client = Client.init();
    defer client.deinit();
    try client.request(1, "POST", "/echo", 0);
    try client.raw(.data, 0, 1, "hel");
    try client.raw(.data, 0, 1, "");
    try client.raw(.data, frame.flags.padded | frame.flags.end_stream, 1, &.{ 2, 'l', 'o', 0, 0 });
    var server = Server.init(.{});
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    try testing.expectEqualStrings("hello", try server.body(1));
    var updates: usize = 0;
    for (try server.frames()) |seen| updates += @intFromBool(seen.header.kind == .window_update);
    // The connection for each DATA with bytes, the stream for the first only (the last ends it).
    try testing.expectEqual(@as(usize, 3), updates);
}

test "a header block goes on in CONTINUATION; trailers are read and dropped" {
    var block = Writer.Allocating.init(testing.allocator);
    defer block.deinit();
    try hpack.encode(&block.writer, &.{
        .{ .name = ":method", .value = "POST" }, .{ .name = ":scheme", .value = "http" }, .{ .name = ":path", .value = "/e" },
    });
    const half = block.written().len / 2;
    var client = Client.init();
    defer client.deinit();
    // Priority, then the first half of the block.
    try client.raw(.headers, frame.flags.priority, 1, &.{ 0, 0, 0, 0, 16 });
    try client.raw(.continuation, 0, 1, block.written()[0..half]);
    try client.raw(.continuation, frame.flags.end_headers, 1, block.written()[half..]);
    try client.raw(.data, 0, 1, "x");
    var trailer = Writer.Allocating.init(testing.allocator);
    defer trailer.deinit();
    try hpack.encode(&trailer.writer, &.{.{ .name = "x-sum", .value = "1" }});
    try client.raw(.headers, frame.flags.end_stream | frame.flags.end_headers, 1, trailer.written());
    var server = Server.init(.{});
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    try testing.expectEqualStrings("x", try server.body(1));
}

test "a response bigger than a frame, and fields bigger than a frame, are split" {
    var client = Client.init();
    defer client.deinit();
    try client.settings(&.{.{ .id = .initial_window_size, .value = 1 << 20 }});
    try client.window(0, 1 << 20);
    try client.get(1, "/big");
    try client.get(3, "/huge");
    var server = Server.init(.{});
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    try testing.expectEqual(@as(usize, 100_000), (try server.body(1)).len);
    try testing.expect((try server.first(.continuation, 3)) != null);
    try testing.expectEqual(@as(usize, 20_000), (try server.fieldsOf(3))[1].value.len);
}

test "an answer the windows hold waits for WINDOW_UPDATE, of the stream and of the connection" {
    var client = Client.init();
    defer client.deinit();
    try client.settings(&.{.{ .id = .initial_window_size, .value = 0 }});
    try client.get(1, "/big");
    try client.request(3, "POST", "/e", 0);
    var server = Server.init(.{});
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    try testing.expectEqual(@as(usize, 0), (try server.body(1)).len);
    // A window for a stream still receiving changes nothing yet.
    var more = Client.init();
    defer more.deinit();
    try more.window(3, 10);
    try more.window(1, 100_000);
    try more.settings(&.{.{ .id = .initial_window_size, .value = 10 }});
    try testing.expect(server.feed(more.bytes()));
    // The connection's 65,535 bytes are spent.
    try testing.expectEqual(@as(usize, 65_535), (try server.body(1)).len);
    var rest = Client.init();
    defer rest.deinit();
    try rest.window(0, 40_000);
    try testing.expect(server.feed(rest.bytes()));
    try testing.expectEqual(@as(usize, 100_000), (try server.body(1)).len);
}

test "a SETTINGS that shrinks the window stops the answer until it grows" {
    var client = Client.init();
    defer client.deinit();
    try client.get(1, "/big");
    var server = Server.init(.{});
    defer server.deinit();
    const before = server.feed(client.bytes());
    try testing.expect(before);
    var shrink = Client.init();
    defer shrink.deinit();
    try shrink.settings(&.{.{ .id = .initial_window_size, .value = 0 }});
    try shrink.window(1, 1);
    try testing.expect(server.feed(shrink.bytes()));
    try testing.expectEqual(@as(usize, 1), server.session.streams.items.len);
    // DATA on a stream whose side already ended resets it.
    var late = Client.init();
    defer late.deinit();
    try late.raw(.data, 0, 1, "z");
    try testing.expect(server.feed(late.bytes()));
    try testing.expectEqual(frame.ErrorCode.stream_closed, (try server.resetOf(1)).?);
}

test "a body above the limit is answered 413 and the rest of the stream reset and dropped" {
    var client = Client.init();
    defer client.deinit();
    try client.request(1, "POST", "/e", 0);
    try client.raw(.data, 0, 1, "12345");
    try client.raw(.data, frame.flags.end_stream, 1, "6");
    try client.request(3, "POST", "/e", 0);
    try client.raw(.data, frame.flags.end_stream, 3, "123456");
    var server = Server.init(.{ .limits = .{ .max_body = 4 } });
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    try testing.expectEqualStrings("413", try server.status(1));
    try testing.expectEqual(frame.ErrorCode.no_error, (try server.resetOf(1)).?);
    try testing.expectEqualStrings("413", try server.status(3));
    try testing.expect((try server.resetOf(3)) == null);
}

fn largeUploads(method: []const u8, path: []const u8) ?usize {
    return if (std.mem.eql(u8, method, "POST") and std.mem.eql(u8, path, "/upload")) 8 else null;
}

test "a route may take a body larger than the others" {
    var client = Client.init();
    defer client.deinit();
    try client.request(1, "POST", "/upload?a=1", 0);
    try client.raw(.data, frame.flags.end_stream, 1, "123456");
    try client.request(3, "POST", "/other", 0);
    try client.raw(.data, frame.flags.end_stream, 3, "123456");
    var server = Server.init(.{ .limits = .{ .max_body = 4, .body_of = largeUploads } });
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    try testing.expectEqualStrings("200", try server.status(1));
    try testing.expectEqualStrings("413", try server.status(3));
}

test "bodies that never end stop at the memory of the connection, and the rest goes on" {
    const piece: [10_000]u8 = @splat('p');
    var client = Client.init();
    defer client.deinit();
    for (0..20) |i| {
        const id: u31 = @intCast(2 * i + 1);
        try client.request(id, "POST", "/e", 0);
        for (0..5) |_| try client.raw(.data, 0, id, &piece);
    }
    var server = Server.init(.{ .max_memory = 200_000 });
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    try testing.expect(server.session.held < 250_000);
    var refused: usize = 0;
    for (0..20) |i| {
        const answered = try server.fieldsOf(@intCast(2 * i + 1));
        if (answered.len > 0 and std.mem.eql(u8, "503", answered[0].value)) refused += 1;
    }
    try testing.expect(refused >= 15);

    // The first stream, taken before, ends as if it were alone.
    var rest = Client.init();
    defer rest.deinit();
    try rest.raw(.data, frame.flags.end_stream, 1, "");
    try testing.expect(server.feed(rest.bytes()));
    try testing.expectEqualStrings("200", try server.status(1));
}

test "answers the client does not take count, and past the memory a new stream is refused" {
    var client = Client.init();
    defer client.deinit();
    try client.settings(&.{.{ .id = .initial_window_size, .value = 0 }});
    for (0..10) |i| try client.get(@intCast(2 * i + 1), "/big");
    var server = Server.init(.{ .max_memory = 300_000 });
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    try testing.expectEqualStrings("200", try server.status(1));
    try testing.expectEqual(frame.ErrorCode.refused_stream, (try server.resetOf(19)).?);

    var taking = Client.init();
    defer taking.deinit();
    try taking.window(0, 1_000_000);
    for (0..10) |i| try taking.window(@intCast(2 * i + 1), 200_000);
    try taking.get(21, "/none");
    try testing.expect(server.feed(taking.bytes()));
    try testing.expectEqual(0, server.session.held);
    try testing.expectEqualStrings("204", try server.status(21));
}

test "requests the handler never sees: 405, 400, 431, malformed" {
    var client = Client.init();
    defer client.deinit();
    try client.request(1, "TRACE", "/", frame.flags.end_stream);
    try client.get(3, "/%zz");
    var bad = Writer.Allocating.init(testing.allocator);
    defer bad.deinit();
    try hpack.encode(&bad.writer, &.{.{ .name = ":path", .value = "/" }});
    try client.raw(.headers, frame.flags.end_headers | frame.flags.end_stream, 5, bad.written());
    var server = Server.init(.{});
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    try testing.expectEqualStrings("405", try server.status(1));
    try testing.expectEqualStrings("400", try server.status(3));
    try testing.expectEqual(frame.ErrorCode.protocol_error, (try server.resetOf(5)).?);
    var many = Client.init();
    defer many.deinit();
    try many.get(1, "/");
    var strict = Server.init(.{ .limits = .{ .max_fields = 3 } });
    defer strict.deinit();
    try testing.expect(strict.feed(many.bytes()));
    try testing.expectEqualStrings("431", try strict.status(1));
}

test "a stream that fails is a 500; past the streams allowed, a stream is refused" {
    var client = Client.init();
    defer client.deinit();
    try client.request(1, "POST", "/e", 0);
    try client.get(3, "/broken");
    var server = Server.init(.{ .max_concurrent_streams = 1 });
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    try testing.expectEqual(frame.ErrorCode.refused_stream, (try server.resetOf(3)).?);
    var next = Client.init();
    defer next.deinit();
    try next.raw(.data, frame.flags.end_stream, 1, "");
    try next.get(5, "/broken");
    try testing.expect(server.feed(next.bytes()));
    try testing.expectEqualStrings("500", try server.status(5));
}

test "a stream with no memory ends the connection" {
    var client = Client.init();
    defer client.deinit();
    try client.get(1, "/starved");
    try expectGoaway(client.bytes(), .internal_error);
}

test "PING is answered, its ACK ignored; PRIORITY ignored; RST_STREAM forgets the stream; GOAWAY ends" {
    var client = Client.init();
    defer client.deinit();
    try client.raw(.ping, 0, 0, "12345678");
    try client.raw(.ping, frame.flags.ack, 0, "12345678");
    try client.raw(.priority, 0, 1, &.{ 0, 0, 0, 0, 1 });
    try client.raw(.priority, 0, 9, &.{0});
    try client.request(1, "POST", "/e", 0);
    try client.raw(.priority, 0, 1, &.{0});
    try client.request(3, "POST", "/e", 0);
    try client.raw(.rst_stream, 0, 3, &.{ 0, 0, 0, 8 });
    try client.raw(.rst_stream, 0, 3, &.{ 0, 0, 0, 8 });
    try client.raw(.data, 0, 3, "late");
    try client.window(3, 5);
    try client.raw(@fromBackingInt(@intCast(0x42)), 0, 0, "unknown");
    try client.raw(.settings, frame.flags.ack, 0, "");
    try client.raw(.goaway, 0, 0, &.{ 0, 0, 0, 0, 0, 0, 0, 0 });
    var server = Server.init(.{});
    defer server.deinit();
    try testing.expect(!server.feed(client.bytes()));
    const pong = (try server.first(.ping, 0)).?;
    try testing.expect(pong.header.has(frame.flags.ack));
    try testing.expectEqual(frame.ErrorCode.frame_size_error, (try server.resetOf(1)).?);
    try testing.expectEqual(frame.ErrorCode.frame_size_error, (try server.resetOf(9)).?);
    try testing.expectEqual(frame.ErrorCode.no_error, (try server.goaway()).?);
    try testing.expectEqual(@as(usize, 0), server.session.streams.items.len);
}

test "WINDOW_UPDATE of zero, or past the largest window, resets the stream" {
    var client = Client.init();
    defer client.deinit();
    try client.request(1, "POST", "/e", 0);
    try client.request(3, "POST", "/e", 0);
    try client.window(1, 0);
    try client.window(3, std.math.maxInt(u31));
    var server = Server.init(.{});
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    try testing.expectEqual(frame.ErrorCode.protocol_error, (try server.resetOf(1)).?);
    try testing.expectEqual(frame.ErrorCode.flow_control_error, (try server.resetOf(3)).?);
}

fn headerBlock(fields: []const hpack.Field) ![]u8 {
    var block = Writer.Allocating.init(testing.allocator);
    errdefer block.deinit();
    try hpack.encode(&block.writer, fields);
    return block.toOwnedSlice();
}

const get_root = [_]hpack.Field{ .{ .name = ":method", .value = "GET" }, .{ .name = ":scheme", .value = "http" }, .{ .name = ":path", .value = "/" } };

/// A connection error from `frames`, written by `build`.
fn connectionError(build: *const fn (*Client) anyerror!void, code: frame.ErrorCode) !void {
    var client = Client.init();
    defer client.deinit();
    try build(&client);
    try expectGoaway(client.bytes(), code);
}

const errors = struct {
    fn oversized(c: *Client) !void {
        try frame.writeHeader(&c.out.writer, .{ .length = frame.min_frame_size + 1, .kind = .data, .stream = 1 });
        try c.out.writer.splatByteAll(0, frame.min_frame_size + 1);
    }
    fn notContinuation(c: *Client) !void {
        try c.raw(.headers, 0, 1, "");
        try c.raw(.data, 0, 1, "");
    }
    fn otherContinuation(c: *Client) !void {
        try c.raw(.headers, 0, 1, "");
        try c.raw(.continuation, 0, 3, "");
    }
    fn loneContinuation(c: *Client) !void {
        try c.raw(.continuation, 0, 1, "");
    }
    fn headersOnZero(c: *Client) !void {
        try c.raw(.headers, 0, 0, "");
    }
    fn shortPriority(c: *Client) !void {
        try c.raw(.headers, frame.flags.priority, 1, "abc");
    }
    fn badPadding(c: *Client) !void {
        try c.raw(.headers, frame.flags.padded, 1, &.{5});
    }
    fn emptyPadded(c: *Client) !void {
        try c.raw(.data, frame.flags.padded, 1, "");
    }
    fn evenStream(c: *Client) !void {
        try c.get(2, "/");
    }
    fn reusedStream(c: *Client) !void {
        try c.get(3, "/");
        try c.get(1, "/");
    }
    fn trailersOpen(c: *Client) !void {
        try c.request(1, "POST", "/e", 0);
        try c.raw(.headers, frame.flags.end_headers, 1, "");
    }
    fn hugeBlock(c: *Client) !void {
        const zeros: [9000]u8 = @splat(0);
        try c.raw(.headers, 0, 1, &zeros);
        try c.raw(.continuation, 0, 1, &zeros);
        try c.raw(.continuation, 0, 1, &zeros);
        try c.raw(.continuation, 0, 1, &zeros);
    }
    /// A small block that repeats a large entry of the table: 60 kB of fields.
    fn bomb(c: *Client) !void {
        try c.raw(.headers, frame.flags.end_headers | frame.flags.end_stream, 1, "\x40\x01x\x7f\xb9\x16" ++ @as([3000]u8, @splat('X')) ++ @as([20]u8, @splat(0xbe)));
    }
    fn badBlock(c: *Client) !void {
        try c.raw(.headers, frame.flags.end_headers, 1, &.{0x80});
    }
    fn dataOnZero(c: *Client) !void {
        try c.raw(.data, 0, 0, "x");
    }
    fn dataIdle(c: *Client) !void {
        try c.raw(.data, 0, 1, "x");
    }
    fn priorityZero(c: *Client) !void {
        try c.raw(.priority, 0, 0, &.{ 0, 0, 0, 0, 1 });
    }
    fn resetZero(c: *Client) !void {
        try c.raw(.rst_stream, 0, 0, &.{ 0, 0, 0, 0 });
    }
    fn resetShort(c: *Client) !void {
        try c.raw(.rst_stream, 0, 1, &.{0});
    }
    fn resetIdle(c: *Client) !void {
        try c.raw(.rst_stream, 0, 5, &.{ 0, 0, 0, 0 });
    }
    fn settingsOnStream(c: *Client) !void {
        try c.raw(.settings, 0, 1, "");
    }
    fn settingsAckBody(c: *Client) !void {
        try c.raw(.settings, frame.flags.ack, 0, &.{ 0, 0, 0, 0, 0, 0 });
    }
    fn settingsBad(c: *Client) !void {
        try c.settings(&.{.{ .id = .enable_push, .value = 9 }});
    }
    fn settingsOverflow(c: *Client) !void {
        try c.request(1, "POST", "/e", 0);
        try c.window(1, std.math.maxInt(u31) - frame.default_window);
        try c.settings(&.{.{ .id = .initial_window_size, .value = frame.default_window + 1 }});
    }
    fn push(c: *Client) !void {
        try c.raw(.push_promise, 0, 1, "");
    }
    fn pingOnStream(c: *Client) !void {
        try c.raw(.ping, 0, 1, "12345678");
    }
    fn pingShort(c: *Client) !void {
        try c.raw(.ping, 0, 0, "1");
    }
    fn goawayOnStream(c: *Client) !void {
        try c.raw(.goaway, 0, 1, &.{ 0, 0, 0, 0, 0, 0, 0, 0 });
    }
    fn windowShort(c: *Client) !void {
        try c.raw(.window_update, 0, 0, &.{0});
    }
    fn windowZero(c: *Client) !void {
        try c.window(0, 0);
    }
    fn windowOverflow(c: *Client) !void {
        try c.window(0, std.math.maxInt(u31));
    }
    fn windowIdle(c: *Client) !void {
        try c.window(7, 1);
    }
};

test "connection errors end with GOAWAY and their code" {
    try connectionError(errors.oversized, .frame_size_error);
    try connectionError(errors.notContinuation, .protocol_error);
    try connectionError(errors.otherContinuation, .protocol_error);
    try connectionError(errors.loneContinuation, .protocol_error);
    try connectionError(errors.headersOnZero, .protocol_error);
    try connectionError(errors.shortPriority, .frame_size_error);
    try connectionError(errors.badPadding, .protocol_error);
    try connectionError(errors.emptyPadded, .protocol_error);
    try connectionError(errors.evenStream, .protocol_error);
    try connectionError(errors.reusedStream, .stream_closed);
    try connectionError(errors.trailersOpen, .protocol_error);
    try connectionError(errors.hugeBlock, .enhance_your_calm);
    try connectionError(errors.bomb, .enhance_your_calm);
    try connectionError(errors.badBlock, .compression_error);
    try connectionError(errors.dataOnZero, .protocol_error);
    try connectionError(errors.dataIdle, .protocol_error);
    try connectionError(errors.priorityZero, .protocol_error);
    try connectionError(errors.resetZero, .protocol_error);
    try connectionError(errors.resetShort, .frame_size_error);
    try connectionError(errors.resetIdle, .protocol_error);
    try connectionError(errors.settingsOnStream, .protocol_error);
    try connectionError(errors.settingsAckBody, .frame_size_error);
    try connectionError(errors.settingsBad, .protocol_error);
    try connectionError(errors.settingsOverflow, .flow_control_error);
    try connectionError(errors.push, .protocol_error);
    try connectionError(errors.pingOnStream, .protocol_error);
    try connectionError(errors.pingShort, .frame_size_error);
    try connectionError(errors.goawayOnStream, .protocol_error);
    try connectionError(errors.windowShort, .frame_size_error);
    try connectionError(errors.windowZero, .protocol_error);
    try connectionError(errors.windowOverflow, .flow_control_error);
    try connectionError(errors.windowIdle, .protocol_error);
}

test "trailers after an early answer are read and dropped, the answer sent or not, and the connection goes on" {
    const block = try headerBlock(&.{.{ .name = "x-sum", .value = "1" }});
    defer testing.allocator.free(block);
    const last = frame.flags.end_stream | frame.flags.end_headers;
    var client = Client.init();
    defer client.deinit();
    // A 413 already sent, and the stream reset; its trailers put a field in the table that the next request uses.
    try client.request(1, "POST", "/e", 0);
    try client.raw(.data, 0, 1, "12345");
    try client.raw(.headers, frame.flags.end_stream, 1, "\x40\x05x-sum\x011");
    try client.raw(.continuation, frame.flags.end_headers, 1, "");
    try client.raw(.headers, last, 3, "\x82\x86\x84\xbe");
    var server = Server.init(.{ .limits = .{ .max_body = 4 } });
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    try testing.expectEqualStrings("413", try server.status(1));
    try testing.expectEqualStrings("200", try server.status(3));
    // The trailers of a stream come once.
    var again = Client.init();
    defer again.deinit();
    try again.raw(.headers, last, 1, block);
    try testing.expect(!server.feed(again.bytes()));
    try testing.expectEqual(frame.ErrorCode.stream_closed, (try server.goaway()).?);
}

test "trailers of a stream whose early answer waits for a window are dropped, and the answer goes on" {
    const block = try headerBlock(&.{.{ .name = "x-sum", .value = "1" }});
    defer testing.allocator.free(block);
    var client = Client.init();
    defer client.deinit();
    try client.request(1, "POST", "/e", 0);
    var server = Server.init(.{});
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    // As an answer given before the request ended would be left.
    const stream = server.session.streams.items[0];
    stream.state = .answering;
    stream.pending = "ok";
    var rest = Client.init();
    defer rest.deinit();
    try rest.raw(.headers, frame.flags.end_stream | frame.flags.end_headers, 1, block);
    try rest.window(1, 1);
    try testing.expect(server.feed(rest.bytes()));
    try testing.expectEqualStrings("ok", try server.body(1));
    try testing.expectEqual(null, try server.resetOf(1));
}

test "a client that asks for a smaller table is told once that nothing goes there" {
    var client = Client.init();
    defer client.deinit();
    try client.settings(&.{ .{ .id = .header_table_size, .value = 0 }, .{ .id = .header_table_size, .value = 8192 } });
    try client.get(1, "/none");
    try client.get(3, "/none");
    var server = Server.init(.{});
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    try testing.expectEqual(0x20, (try server.first(.headers, 1)).?.payload[0]);
    try testing.expectEqualStrings("204", try server.status(1));
    try testing.expect((try server.first(.headers, 3)).?.payload[0] != 0x20);
}

test "trailers on a stream the client had ended are a protocol error" {
    const block = try headerBlock(&get_root);
    defer testing.allocator.free(block);
    var client = Client.init();
    defer client.deinit();
    try client.settings(&.{.{ .id = .initial_window_size, .value = 0 }});
    try client.request(1, "POST", "/big", 0);
    try client.raw(.data, frame.flags.end_stream, 1, "");
    try client.raw(.headers, frame.flags.end_stream | frame.flags.end_headers, 1, block);
    try expectGoaway(client.bytes(), .protocol_error);
}

test "a frame cut short ends the connection with nothing written" {
    var server = Server.init(.{});
    defer server.deinit();
    try testing.expect(!server.feed(&.{ 0, 0, 4, 6 }));
    try testing.expect((try server.goaway()) == null);
}

/// A writer that takes `capacity` bytes, then fails: its drain always does.
const Failing = struct {
    buffer: [64]u8 = undefined,
    writer: Writer,

    fn init(self: *Failing, capacity: usize) void {
        self.writer = .{ .vtable = &.{ .drain = drain }, .buffer = self.buffer[0..capacity] };
    }

    fn drain(_: *Writer, _: []const []const u8, _: usize) Writer.Error!usize {
        return error.WriteFailed;
    }
};

test "a writer that fails ends the connection, GOAWAY or not" {
    var client = Client.init();
    defer client.deinit();
    try client.raw(.ping, 0, 0, "12345678");
    var failing: Failing = undefined;
    // Room for the PING's answer, none to flush it.
    failing.init(17);
    var session: Session = .init(testing.allocator, .{}, handler);
    defer session.deinit();
    var reader = std.Io.Reader.fixed(client.bytes());
    try testing.expect(!session.step(&reader, &failing.writer));
    // No room for the answer: the write itself fails.
    failing.init(4);
    reader = std.Io.Reader.fixed(client.bytes());
    try testing.expect(!session.step(&reader, &failing.writer));
    // Room for GOAWAY, none to flush it; then none for GOAWAY.
    var bad = Client.init();
    defer bad.deinit();
    try bad.raw(.push_promise, 0, 1, "");
    failing.init(17);
    reader = std.Io.Reader.fixed(bad.bytes());
    try testing.expect(!session.step(&reader, &failing.writer));
    failing.init(4);
    reader = std.Io.Reader.fixed(bad.bytes());
    try testing.expect(!session.step(&reader, &failing.writer));
    failing.init(17);
    session.goAway(&failing.writer);
    failing.init(4);
    session.goAway(&failing.writer);
}

test "every allocation failing in turn ends the connection cleanly" {
    var client = Client.init();
    defer client.deinit();
    try client.request(1, "POST", "/e", 0);
    try client.raw(.data, frame.flags.end_stream, 1, "hello");
    try client.get(3, "/stream");
    try client.heavy(5);
    // No path whose handler allocates: a handler that runs out of memory answers 500, the connection goes on.
    var index: usize = 0;
    while (true) : (index += 1) {
        var failing = std.testing.FailingAllocator.init(testing.allocator, .{ .fail_index = index });
        var session: Session = .init(failing.allocator(), .{}, handler);
        defer session.deinit();
        var out = Writer.Allocating.init(testing.allocator);
        defer out.deinit();
        var reader = std.Io.Reader.fixed(client.bytes());
        var ended = false;
        while (reader.bufferedLen() > 0) {
            if (!session.step(&reader, &out.writer)) {
                ended = true;
                break;
            }
        }
        if (!failing.has_induced_failure) break;
        try testing.expect(ended);
    }
}

test "no memory while the request or its answer is built ends the connection" {
    const echo = [_]hpack.Field{
        .{ .name = ":method", .value = "POST" }, .{ .name = ":scheme", .value = "http" }, .{ .name = ":path", .value = "/e" },
    };
    var index: usize = 0;
    while (true) : (index += 1) {
        var server = Server.init(.{});
        defer server.deinit();
        var opening = Client.init();
        defer opening.deinit();
        try opening.request(1, "POST", "/e", 0);
        try testing.expect(server.feed(opening.bytes()));
        // The stream's arena starts over on an allocator that fails, from the request on.
        // No resize either: with large pages the arena would grow its chunk in place, and never ask for another.
        var failing = std.testing.FailingAllocator.init(testing.allocator, .{ .fail_index = index, .resize_fail_index = 0 });
        const stream = server.session.streams.items[0];
        stream.arena.deinit();
        stream.arena = .init(failing.allocator());
        stream.fields = &echo;
        stream.body = .empty;
        var closing = Client.init();
        defer closing.deinit();
        try closing.raw(.data, frame.flags.end_stream, 1, "");
        const kept = server.feed(closing.bytes());
        if (!failing.has_induced_failure) {
            try testing.expect(kept);
            break;
        }
        try testing.expect(!kept);
    }
}

test "no memory while a header block is decoded ends the connection" {
    // In Huffman, `a` takes 5 bits: the decoded block is far larger than the block, beyond the arena's first chunk.
    const value: [3000]u8 = @splat('a');
    const block = try headerBlock(&(get_root ++ [_]hpack.Field{.{ .name = "x-long", .value = &value }}));
    defer testing.allocator.free(block);
    var index: usize = 0;
    while (true) : (index += 1) {
        var server = Server.init(.{});
        defer server.deinit();
        var opening = Client.init();
        defer opening.deinit();
        try opening.raw(.headers, frame.flags.end_stream, 1, "");
        try testing.expect(server.feed(opening.bytes()));
        // No resize either: with large pages the arena would grow its chunk in place, and never ask for another.
        var failing = std.testing.FailingAllocator.init(testing.allocator, .{ .fail_index = index, .resize_fail_index = 0 });
        const stream = server.session.streams.items[0];
        stream.arena.deinit();
        stream.arena = .init(failing.allocator());
        var closing = Client.init();
        defer closing.deinit();
        try closing.raw(.continuation, frame.flags.end_headers, 1, block);
        const kept = server.feed(closing.bytes());
        if (!failing.has_induced_failure) {
            try testing.expect(kept);
            break;
        }
        try testing.expect(!kept);
    }
}

test "frames that carry nothing end the connection past their limit; requests, bodies and answers start the count again" {
    const kinds = [_]frame.Type{ .ping, .data, .settings, .priority };
    const payloads = [_][]const u8{ "12345678", "", "", &.{ 0, 0, 0, 0, 1 } };
    for (kinds, payloads) |kind, payload| {
        var client = Client.init();
        defer client.deinit();
        try client.request(1, "POST", "/e", 0);
        for (0..8) |_| try client.raw(kind, 0, if (kind == .data or kind == .priority) 1 else 0, payload);
        var server = Server.init(.{ .max_idle_frames = 8 });
        defer server.deinit();
        try testing.expect(!server.feed(client.bytes()));
        try testing.expectEqual(frame.ErrorCode.enhance_your_calm, (try server.goaway()).?);
    }
    var client = Client.init();
    defer client.deinit();
    try client.request(1, "POST", "/e", 0);
    for (0..20) |_| {
        for (0..6) |_| try client.raw(.ping, 0, 0, "12345678");
        try client.raw(.data, 0, 1, "x");
    }
    var server = Server.init(.{ .max_idle_frames = 8 });
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
}

test "a request that takes too long to arrive has its stream reset; in the middle of its fields, the connection ends" {
    var client = Client.init();
    defer client.deinit();
    try client.request(1, "POST", "/e", 0);
    var server = Server.init(.{ .arrival_ms = 60_000 });
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    server.session.streams.items[0].pace.began_ms -= 60_001;
    var ping = Client.init();
    defer ping.deinit();
    try ping.raw(.ping, 0, 0, "12345678");
    try testing.expect(server.feed(ping.bytes()));
    try testing.expectEqual(frame.ErrorCode.cancel, (try server.resetOf(1)).?);
    try testing.expectEqual(@as(usize, 0), server.session.streams.items.len);

    var partial = Client.init();
    defer partial.deinit();
    try partial.raw(.headers, 0, 3, "");
    try testing.expect(server.feed(partial.bytes()));
    server.session.streams.items[0].pace.began_ms -= 60_001;
    var more = Client.init();
    defer more.deinit();
    try more.raw(.continuation, 0, 3, "");
    try testing.expect(!server.feed(more.bytes()));
    try testing.expectEqual(frame.ErrorCode.enhance_your_calm, (try server.goaway()).?);
}

test "an answer the client takes too long to accept has its stream reset" {
    var client = Client.init();
    defer client.deinit();
    try client.settings(&.{.{ .id = .initial_window_size, .value = 0 }});
    try client.get(1, "/big");
    var server = Server.init(.{ .drain_ms = 60_000 });
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    var ping = Client.init();
    defer ping.deinit();
    try ping.raw(.ping, 0, 0, "12345678");
    try testing.expect(server.feed(ping.bytes()));
    try testing.expectEqual(@as(usize, 1), server.session.streams.items.len);
    server.session.streams.items[0].drain.began_ms -= 60_001;
    var more = Client.init();
    defer more.deinit();
    try more.raw(.ping, 0, 0, "12345678");
    try testing.expect(server.feed(more.bytes()));
    try testing.expectEqual(frame.ErrorCode.cancel, (try server.resetOf(1)).?);
    try testing.expectEqual(0, server.session.held);
}

test "a slow answer in the middle of the fields of another stream is reset; of its own trailers, the connection ends" {
    var client = Client.init();
    defer client.deinit();
    try client.settings(&.{.{ .id = .initial_window_size, .value = 0 }});
    try client.get(1, "/big");
    try client.raw(.headers, 0, 3, "");
    var server = Server.init(.{ .drain_ms = 60_000 });
    defer server.deinit();
    try testing.expect(server.feed(client.bytes()));
    server.session.streams.items[0].drain.began_ms -= 60_001;
    var more = Client.init();
    defer more.deinit();
    try more.raw(.continuation, 0, 3, "");
    try testing.expect(server.feed(more.bytes()));
    try testing.expectEqual(frame.ErrorCode.cancel, (try server.resetOf(1)).?);
    server.session.streams.items[0].state = .answering;
    server.session.streams.items[0].drain = .{ .grace_ms = 1, .began_ms = 0 };
    var last = Client.init();
    defer last.deinit();
    try last.raw(.continuation, 0, 3, "");
    try testing.expect(!server.feed(last.bytes()));
    try testing.expectEqual(frame.ErrorCode.enhance_your_calm, (try server.goaway()).?);
}

test "the memory of every connection together has its own limit, given back as the streams end" {
    var total: std.atomic.Value(usize) = .init(0);
    const config: sessions.Config = .{ .total = &total, .max_total_memory = 150_000 };
    var client = Client.init();
    defer client.deinit();
    try client.settings(&.{.{ .id = .initial_window_size, .value = 0 }});
    try client.get(1, "/big");
    var first = Server.init(config);
    try testing.expect(first.feed(client.bytes()));
    try testing.expect(total.load(.monotonic) > 0);
    total.store(150_000 + total.load(.monotonic), .monotonic);
    var other = Client.init();
    defer other.deinit();
    try other.get(1, "/none");
    var second = Server.init(config);
    defer second.deinit();
    try testing.expect(second.feed(other.bytes()));
    try testing.expectEqual(frame.ErrorCode.refused_stream, (try second.resetOf(1)).?);
    total.store(first.session.held, .monotonic);
    first.deinit();
    try testing.expectEqual(0, total.load(.monotonic));
}
