const std = @import("std");
const Writer = std.Io.Writer;
const testing = std.testing;

const calls = @import("protocol/http/call.zig");
const parser = @import("protocol/http/parser.zig");
const client = @import("protocol/http2/client.zig");
const frame = @import("protocol/http2/frame.zig");
const hpack = @import("protocol/http2/hpack.zig");

/// What the server says, frame by frame.
const Script = struct {
    out: Writer.Allocating,

    fn init() Script {
        return .{ .out = .init(testing.allocator) };
    }

    fn deinit(self: *Script) void {
        self.out.deinit();
    }

    fn settings(self: *Script, values: []const frame.Setting) !void {
        try frame.writeSettings(&self.out.writer, values);
    }

    fn raw(self: *Script, kind: frame.Type, flags: u8, stream: u31, payload: []const u8) !void {
        try frame.write(&self.out.writer, kind, flags, stream, payload);
    }

    fn headers(self: *Script, stream: u31, flags: u8, fields: []const hpack.Field) !void {
        var block = Writer.Allocating.init(testing.allocator);
        defer block.deinit();
        try hpack.encode(&block.writer, fields);
        try self.raw(.headers, flags, stream, block.written());
    }

    fn status(self: *Script, stream: u31, flags: u8, code: []const u8) !void {
        try self.headers(stream, flags | frame.flags.end_headers, &.{.{ .name = ":status", .value = code }});
    }

    fn bytes(self: *Script) []const u8 {
        return self.out.written();
    }
};

const ok_get: calls.Call = .{ .method = .get, .path = "/me" };

/// A connection after the handshake with the server's SETTINGS.
fn opened(gpa: std.mem.Allocator, limits: parser.Limits) !client.Connection {
    var connection: client.Connection = .init(gpa, limits);
    errdefer connection.deinit();
    var script = Script.init();
    defer script.deinit();
    try script.settings(&.{});
    var reader = std.Io.Reader.fixed(script.bytes());
    var out = Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    try connection.handshake(&reader, &out.writer);
    return connection;
}

/// The exchange of `call` against what `script` says; `sent` gets what the client wrote.
fn run(connection: *client.Connection, arena: std.mem.Allocator, script: *Script, call: calls.Call, sent: *Writer.Allocating) client.Error!calls.Reply {
    var reader = std.Io.Reader.fixed(script.bytes());
    return connection.exchange(arena, &reader, &sent.writer, "api:8080", call);
}

fn expectReply(script: *Script, call: calls.Call) !calls.Reply {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var connection = try opened(testing.allocator, .{});
    defer connection.deinit();
    var sent = Writer.Allocating.init(testing.allocator);
    defer sent.deinit();
    const reply = try run(&connection, arena.allocator(), script, call, &sent);
    return .{ .status = reply.status, .body = try testing.allocator.dupe(u8, reply.body) };
}

fn expectFailure(expected: client.Error, script: *Script, call: calls.Call) !void {
    try expectFailureWith(expected, script, call, .{});
}

fn expectFailureWith(expected: client.Error, script: *Script, call: calls.Call, limits: parser.Limits) !void {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var connection = try opened(testing.allocator, limits);
    defer connection.deinit();
    var sent = Writer.Allocating.init(testing.allocator);
    defer sent.deinit();
    try testing.expectError(expected, run(&connection, arena.allocator(), script, call, &sent));
}

test "open writes the preface and the client's SETTINGS" {
    var connection: client.Connection = .init(testing.allocator, .{});
    defer connection.deinit();
    var out = Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    try connection.open(&out.writer);
    try testing.expect(std.mem.startsWith(u8, out.written(), frame.preface));
    try testing.expectEqual(frame.preface.len + 9 + 12, out.written().len);
}

test "the handshake takes the server's SETTINGS and acknowledges them; anything else is not HTTP/2" {
    var script = Script.init();
    defer script.deinit();
    try script.settings(&.{.{ .id = .max_frame_size, .value = 20_000 }});
    var connection: client.Connection = .init(testing.allocator, .{});
    defer connection.deinit();
    var reader = std.Io.Reader.fixed(script.bytes());
    var out = Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    try connection.handshake(&reader, &out.writer);
    try testing.expectEqual(20_000, connection.peer.max_frame_size);
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0, 4, 1, 0, 0, 0, 0 }, out.written());

    const not_http2 = [_][]const u8{
        "HTTP/1.1 400 Bad Request\r\n\r\n",
        "",
        &.{ 0, 0, 0, 4, 1, 0, 0, 0, 0 }, // an ACK
        &.{ 0, 0, 0, 4, 0, 0, 0, 0, 1 }, // on a stream
        &.{ 0, 0, 0, 1, 0, 0, 0, 0, 0 }, // not SETTINGS
        &.{ 0, 0x40, 0x02, 4, 0, 0, 0, 0, 0 }, // longer than a frame may be
        &.{ 0, 0, 5, 4, 0, 0, 0, 0, 0 }, // not a whole number of settings
        &.{ 0, 0, 6, 4, 0, 0, 0, 0, 0, 0, 2 }, // cut short
    };
    for (not_http2) |bytes| {
        var other: client.Connection = .init(testing.allocator, .{});
        defer other.deinit();
        var from = std.Io.Reader.fixed(bytes);
        try testing.expectError(error.NotHttp2, other.handshake(&from, &out.writer));
    }
    var bad = Script.init();
    defer bad.deinit();
    try bad.settings(&.{.{ .id = .enable_push, .value = 2 }});
    var from = std.Io.Reader.fixed(bad.bytes());
    try testing.expectError(error.ProtocolError, connection.handshake(&from, &out.writer));
}

test "a call goes out on a new stream and its reply comes back, fields and body" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var connection = try opened(testing.allocator, .{});
    defer connection.deinit();
    var script = Script.init();
    defer script.deinit();
    try script.headers(1, frame.flags.end_headers, &.{ .{ .name = ":status", .value = "200" }, .{ .name = "content-type", .value = "text/plain" } });
    try script.raw(.data, 0, 1, "h");
    try script.raw(.data, 0, 1, "");
    try script.raw(.data, frame.flags.end_stream, 1, "i");
    var sent = Writer.Allocating.init(testing.allocator);
    defer sent.deinit();
    const fields = [_]@import("protocol/http/headers.zig").Entry{
        .{ .name = "Accept", .value = "x" },
        .{ .name = "Connection", .value = "close" },
    };
    const reply = try run(&connection, arena.allocator(), &script, .{ .method = .get, .path = "/me", .headers = &fields }, &sent);
    try testing.expectEqual(200, reply.status.code());
    try testing.expectEqualStrings("text/plain", reply.header("content-type").?);
    try testing.expectEqualStrings("hi", reply.body);
    // HEADERS ending the stream, then the windows of the two DATA with bytes.
    var written = std.Io.Reader.fixed(sent.written());
    const head = try frame.readHeader(&written);
    try testing.expectEqual(frame.Type.headers, head.kind);
    try testing.expect(head.has(frame.flags.end_stream) and head.has(frame.flags.end_headers));
    try testing.expectEqual(3, connection.next_stream);

    var second = Script.init();
    defer second.deinit();
    try second.status(3, frame.flags.end_stream, "204");
    const empty = try run(&connection, arena.allocator(), &second, ok_get, &sent);
    try testing.expectEqual(204, empty.status.code());
}

test "a body goes in frames as large as the server takes, waiting for its windows" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var connection = try opened(testing.allocator, .{});
    defer connection.deinit();
    var script = Script.init();
    defer script.deinit();
    // The stream's window is 4 bytes until the server opens it.
    try script.settings(&.{.{ .id = .initial_window_size, .value = 4 }});
    try script.raw(.window_update, 0, 1, &.{ 0, 0, 0x80, 0 });
    try script.status(1, frame.flags.end_stream, "201");
    connection.peer.initial_window_size = 4;
    var sent = Writer.Allocating.init(testing.allocator);
    defer sent.deinit();
    const body = try arena.allocator().alloc(u8, 20_000);
    @memset(body, 'b');
    const reply = try run(&connection, arena.allocator(), &script, .{ .method = .post, .path = "/x", .body = body }, &sent);
    try testing.expectEqual(201, reply.status.code());
}

test "a server that answers before the body is sent ends the call" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var connection = try opened(testing.allocator, .{});
    defer connection.deinit();
    connection.window = 0;
    var script = Script.init();
    defer script.deinit();
    try script.status(1, frame.flags.end_stream, "413");
    var sent = Writer.Allocating.init(testing.allocator);
    defer sent.deinit();
    const reply = try run(&connection, arena.allocator(), &script, .{ .method = .post, .path = "/x", .body = "abc" }, &sent);
    try testing.expectEqual(413, reply.status.code());
}

test "a head larger than the server's frames goes on in CONTINUATION" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var connection = try opened(testing.allocator, .{});
    defer connection.deinit();
    var script = Script.init();
    defer script.deinit();
    try script.status(1, frame.flags.end_stream, "200");
    var sent = Writer.Allocating.init(testing.allocator);
    defer sent.deinit();
    const value = try arena.allocator().alloc(u8, 20_000);
    @memset(value, 'v');
    const fields = [_]@import("protocol/http/headers.zig").Entry{.{ .name = "x-big", .value = value }};
    _ = try run(&connection, arena.allocator(), &script, .{ .method = .get, .path = "/", .headers = &fields }, &sent);
    var reader = std.Io.Reader.fixed(sent.written());
    const first = try frame.readHeader(&reader);
    try testing.expect(!first.has(frame.flags.end_headers));
    try reader.discardAll(first.length);
    try testing.expectEqual(frame.Type.continuation, (try frame.readHeader(&reader)).kind);
}

test "informational replies are skipped, padding and priority read, trailers dropped" {
    var script = Script.init();
    defer script.deinit();
    try script.status(1, 0, "100");
    // HEADERS padded, with priority, and the block in a CONTINUATION.
    var block = Writer.Allocating.init(testing.allocator);
    defer block.deinit();
    try hpack.encode(&block.writer, &.{.{ .name = ":status", .value = "200" }});
    var payload = Writer.Allocating.init(testing.allocator);
    defer payload.deinit();
    try payload.writer.writeAll(&.{ 2, 0, 0, 0, 0, 16 });
    try payload.writer.writeAll(block.written()[0..1]);
    try payload.writer.writeAll(&.{ 0, 0 });
    try script.raw(.headers, frame.flags.padded | frame.flags.priority, 1, payload.written());
    try script.raw(.continuation, 0, 1, block.written()[1..]);
    try script.raw(.continuation, frame.flags.end_headers, 1, "");
    try script.raw(.data, frame.flags.padded, 1, &.{ 1, 'o', 'k', 0 });
    try script.raw(.priority, 0, 1, &.{ 0, 0, 0, 0, 16 });
    try script.raw(@fromBackingInt(@intCast(0xbb)), 0, 0, "?");
    try script.headers(1, frame.flags.end_headers | frame.flags.end_stream, &.{.{ .name = "x-trailer", .value = "1" }});
    const reply = try expectReply(&script, ok_get);
    defer testing.allocator.free(reply.body);
    try testing.expectEqual(200, reply.status.code());
    try testing.expectEqualStrings("ok", reply.body);
}

test "control frames from the server: SETTINGS, PING, WINDOW_UPDATE, RST_STREAM and GOAWAY of other streams" {
    var script = Script.init();
    defer script.deinit();
    try script.raw(.settings, frame.flags.ack, 0, "");
    try script.settings(&.{.{ .id = .initial_window_size, .value = 100 }});
    try script.raw(.ping, 0, 0, "12345678");
    try script.raw(.ping, frame.flags.ack, 0, "12345678");
    try script.raw(.window_update, 0, 0, &.{ 0, 0, 1, 0 });
    try script.raw(.window_update, 0, 9, &.{ 0, 0, 1, 0 });
    try script.raw(.rst_stream, 0, 9, &.{ 0, 0, 0, 8 });
    try script.raw(.data, frame.flags.end_stream, 9, "old");
    try script.raw(.goaway, 0, 0, &.{ 0, 0, 0, 1, 0, 0, 0, 0 });
    try script.status(1, frame.flags.end_stream, "200");
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var connection = try opened(testing.allocator, .{});
    defer connection.deinit();
    var sent = Writer.Allocating.init(testing.allocator);
    defer sent.deinit();
    const reply = try run(&connection, arena.allocator(), &script, ok_get, &sent);
    try testing.expectEqual(200, reply.status.code());
    try testing.expect(connection.gone);
    try testing.expectError(error.PeerLeft, run(&connection, arena.allocator(), &script, ok_get, &sent));
}

test "a server that breaks the protocol ends the call" {
    const Case = struct { kind: frame.Type, flags: u8 = 0, stream: u31 = 0, payload: []const u8 = "", err: client.Error };
    const cases = [_]Case{
        .{ .kind = .data, .payload = "x", .err = error.ProtocolError },
        .{ .kind = .data, .stream = 1, .payload = "x", .err = error.ProtocolError },
        .{ .kind = .headers, .stream = 3, .flags = frame.flags.end_headers, .payload = &.{0x88}, .err = error.ProtocolError },
        .{ .kind = .headers, .stream = 1, .flags = frame.flags.priority, .payload = &.{ 0, 0 }, .err = error.FrameSizeError },
        .{ .kind = .headers, .stream = 1, .flags = frame.flags.end_headers, .payload = &.{0xff}, .err = error.CompressionError },
        .{ .kind = .continuation, .stream = 1, .flags = frame.flags.end_headers, .payload = &.{0x88}, .err = error.ProtocolError },
        .{ .kind = .settings, .stream = 1, .err = error.ProtocolError },
        .{ .kind = .settings, .flags = frame.flags.ack, .payload = "x", .err = error.FrameSizeError },
        .{ .kind = .settings, .payload = &.{ 0, 2, 0, 0, 0, 2 }, .err = error.ProtocolError },
        .{ .kind = .ping, .stream = 1, .payload = "12345678", .err = error.ProtocolError },
        .{ .kind = .ping, .payload = "1", .err = error.FrameSizeError },
        .{ .kind = .window_update, .payload = "1", .err = error.FrameSizeError },
        .{ .kind = .window_update, .payload = &.{ 0, 0, 0, 0 }, .err = error.ProtocolError },
        .{ .kind = .window_update, .payload = &.{ 0x7f, 0xff, 0xff, 0xff }, .err = error.FlowControlError },
        .{ .kind = .window_update, .stream = 1, .payload = &.{ 0x7f, 0xff, 0xff, 0xff }, .err = error.FlowControlError },
        .{ .kind = .rst_stream, .payload = &.{ 0, 0, 0, 0 }, .err = error.ProtocolError },
        .{ .kind = .rst_stream, .stream = 1, .payload = "1", .err = error.FrameSizeError },
        .{ .kind = .rst_stream, .stream = 1, .payload = &.{ 0, 0, 0, 2 }, .err = error.StreamReset },
        .{ .kind = .goaway, .stream = 1, .payload = &.{ 0, 0, 0, 0, 0, 0, 0, 0 }, .err = error.ProtocolError },
        .{ .kind = .goaway, .payload = "1", .err = error.FrameSizeError },
        .{ .kind = .goaway, .payload = &.{ 0, 0, 0, 0, 0, 0, 0, 0 }, .err = error.PeerLeft },
        .{ .kind = .push_promise, .stream = 1, .payload = &.{ 0, 0, 0, 2 }, .err = error.ProtocolError },
    };
    for (cases) |case| {
        var script = Script.init();
        defer script.deinit();
        try script.raw(case.kind, case.flags, case.stream, case.payload);
        try expectFailure(case.err, &script, ok_get);
    }
    var big = Script.init();
    defer big.deinit();
    try frame.writeHeader(&big.out.writer, .{ .length = frame.min_frame_size + 1, .kind = .data, .stream = 1 });
    try expectFailure(error.FrameSizeError, &big, ok_get);
    var cut = Script.init();
    defer cut.deinit();
    try expectFailure(error.EndOfStream, &cut, ok_get);
}

test "a header block cut by another frame, informational replies that end, and trailers that do not are refused" {
    var interrupted = Script.init();
    defer interrupted.deinit();
    try interrupted.raw(.headers, 0, 1, &.{0x88});
    try interrupted.raw(.data, 0, 1, "x");
    try expectFailure(error.ProtocolError, &interrupted, ok_get);
    var ended = Script.init();
    defer ended.deinit();
    try ended.status(1, frame.flags.end_stream, "103");
    try expectFailure(error.ProtocolError, &ended, ok_get);
    var trailers = Script.init();
    defer trailers.deinit();
    try trailers.status(1, 0, "200");
    try trailers.status(1, 0, "200");
    try expectFailure(error.ProtocolError, &trailers, ok_get);
    var grown = Script.init();
    defer grown.deinit();
    try grown.raw(.window_update, 0, 1, &.{ 0, 0, 0, 1 });
    try grown.settings(&.{.{ .id = .initial_window_size, .value = std.math.maxInt(u31) }});
    try expectFailure(error.FlowControlError, &grown, ok_get);
}

test "replies whose fields are not those of a reply are refused" {
    const bad = [_][]const hpack.Field{
        &.{.{ .name = "x", .value = "1" }},
        &.{.{ .name = ":status", .value = "20" }},
        &.{.{ .name = ":status", .value = "2x0" }},
        &.{.{ .name = ":status", .value = "999" }},
        &.{ .{ .name = ":status", .value = "200" }, .{ .name = ":path", .value = "/" } },
        &.{ .{ .name = ":status", .value = "200" }, .{ .name = "X-Up", .value = "1" } },
        &.{ .{ .name = ":status", .value = "200" }, .{ .name = "x", .value = "a\rb" } },
    };
    for (bad) |fields| {
        var script = Script.init();
        defer script.deinit();
        try script.headers(1, frame.flags.end_headers | frame.flags.end_stream, fields);
        try expectFailure(error.ProtocolError, &script, ok_get);
    }
    var none = Script.init();
    defer none.deinit();
    try none.raw(.headers, frame.flags.end_headers | frame.flags.end_stream, 1, "");
    try expectFailure(error.ProtocolError, &none, ok_get);
}

test "replies beyond the limits are refused" {
    var many = Script.init();
    defer many.deinit();
    try many.headers(1, frame.flags.end_headers, &.{ .{ .name = ":status", .value = "200" }, .{ .name = "a", .value = "1" }, .{ .name = "b", .value = "2" } });
    try expectFailureWith(error.HeadTooLarge, &many, ok_get, .{ .max_fields = 1 });
    try expectFailureWith(error.HeadTooLarge, &many, ok_get, .{ .max_head = 60 });
    try expectFailureWith(error.HeadTooLarge, &many, ok_get, .{ .max_head = 40 });
    try expectFailureWith(error.HeadTooLarge, &many, ok_get, .{ .max_head = 2 });
    var body = Script.init();
    defer body.deinit();
    try body.status(1, 0, "200");
    try body.raw(.data, 0, 1, "abc");
    try expectFailureWith(error.BodyTooLarge, &body, ok_get, .{ .max_body = 2 });
}

test "calls that cannot go out are refused; stream ids run out" {
    var script = Script.init();
    defer script.deinit();
    try expectFailure(error.InvalidCall, &script, .{ .method = .get, .path = "me" });
    try expectFailure(error.InvalidCall, &script, .{ .method = .get, .path = "" });
    try expectFailure(error.InvalidCall, &script, .{ .method = .get, .path = "/a b" });
    const fields = [_]@import("protocol/http/headers.zig").Entry{.{ .name = "bad name", .value = "1" }};
    try expectFailure(error.InvalidCall, &script, .{ .method = .get, .path = "/", .headers = &fields });
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var connection = try opened(testing.allocator, .{});
    defer connection.deinit();
    var sent = Writer.Allocating.init(testing.allocator);
    defer sent.deinit();
    var reader = std.Io.Reader.fixed("");
    try testing.expectError(error.InvalidCall, connection.exchange(arena.allocator(), &reader, &sent.writer, "a\nb", ok_get));
    connection.next_stream = std.math.maxInt(u31);
    try testing.expectError(error.Exhausted, connection.exchange(arena.allocator(), &reader, &sent.writer, "a", ok_get));
}

test "without memory the call fails cleanly" {
    var script = Script.init();
    defer script.deinit();
    try script.headers(1, frame.flags.end_headers, &.{ .{ .name = ":status", .value = "200" }, .{ .name = "x-a", .value = "1" } });
    try script.raw(.data, frame.flags.end_stream, 1, "ok");
    var index: usize = 0;
    while (true) : (index += 1) {
        var arena = std.heap.ArenaAllocator.init(testing.allocator);
        defer arena.deinit();
        var failing = testing.FailingAllocator.init(arena.allocator(), .{ .fail_index = index });
        var connection = try opened(testing.allocator, .{});
        defer connection.deinit();
        var sent = Writer.Allocating.init(testing.allocator);
        defer sent.deinit();
        const fields = [_]@import("protocol/http/headers.zig").Entry{.{ .name = "x-b", .value = "2" }};
        const reply = run(&connection, failing.allocator(), &script, .{ .method = .post, .path = "/", .headers = &fields }, &sent) catch |err| {
            try testing.expectEqual(error.OutOfMemory, err);
            continue;
        };
        try testing.expectEqualStrings("ok", reply.body);
        break;
    }
}

test "a server that asks for a smaller table is told so in the first call" {
    var connection = try opened(std.testing.allocator, .{});
    defer connection.deinit();
    connection.peer.table_shrunk = true;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    for ([_]u31{ 1, 3 }) |stream| {
        var script = Script.init();
        defer script.deinit();
        try script.status(stream, frame.flags.end_stream, "204");
        var sent = Writer.Allocating.init(std.testing.allocator);
        defer sent.deinit();
        _ = try run(&connection, arena.allocator(), &script, .{ .method = .get, .path = "/" }, &sent);
        // The first byte of the block, after the 9 of the frame.
        try std.testing.expectEqual(stream == 1, sent.written()[9] == 0x20);
    }
}
