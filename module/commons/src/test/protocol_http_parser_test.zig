const std = @import("std");

const http = @import("protocol/http.zig");
const parser = @import("protocol/http/server/parser.zig");

fn parse(arena: *std.heap.ArenaAllocator, text: []const u8, limits: http.Limits) http.ParseError!http.Request {
    var reader = std.Io.Reader.fixed(text);
    return parser.readRequest(arena.allocator(), &reader, limits);
}

fn fails(expected: http.ParseError, text: []const u8, limits: http.Limits) !void {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectError(expected, parse(&arena, text, limits));
}

test "a request line, fields and query" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const request = try parse(&arena, "GET /a%20b/c/?q=1&q=x+y&flag&e=%41 HTTP/1.1\r\nHost:  h \r\nX-A: 1\r\n\r\n", .{});
    try std.testing.expectEqual(.get, request.method);
    try std.testing.expectEqualStrings("/a b/c", request.path);
    try std.testing.expectEqualStrings("x y", request.parameter("q").?);
    try std.testing.expectEqualStrings("", request.parameter("flag").?);
    try std.testing.expectEqualStrings("A", request.parameter("e").?);
    try std.testing.expectEqualStrings("h", request.header("host").?);
    try std.testing.expectEqualStrings("", request.body);
}

test "the root path stays a slash and a plain target has no query" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const request = try parse(&arena, "POST / HTTP/1.0\r\n\r\n", .{});
    try std.testing.expectEqualStrings("/", request.path);
    try std.testing.expectEqual(0, request.query.len);
}

test "the target stays whole when the fields after it move the reader's buffer" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const text = "GET /api/v1/ledgers?q=whole HTTP/1.1\r\nx-a: " ++ @as([40]u8, @splat('a')) ++ "\r\nx-b: " ++ @as([40]u8, @splat('b')) ++ "\r\n\r\n";
    // A buffer that holds one line and little more, filled a few bytes at a time.
    var buffer: [64]u8 = undefined;
    var source: std.testing.Reader = .init(&buffer, &.{.{ .buffer = text }});
    source.artificial_limit = .limited(16);
    const request = try parser.readRequest(arena.allocator(), &source.interface, .{});
    try std.testing.expectEqualStrings("/api/v1/ledgers", request.path);
    try std.testing.expectEqualStrings("whole", request.parameter("q").?);
    try std.testing.expectEqual(@as([40]u8, @splat('a')), request.header("x-a").?[0..40].*);
}

test "a body of fixed length" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const request = try parse(&arena, "PUT /x HTTP/1.1\r\nContent-Length: 5\r\n\r\nhelloEXTRA", .{});
    try std.testing.expectEqualStrings("hello", request.body);
}

test "a chunked body, with extensions and trailers" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const text = "POST /x HTTP/1.1\r\nTransfer-Encoding: Chunked\r\n\r\n3;ext=1\r\nabc\r\n2\r\nde\r\n0\r\nT: v\r\n\r\n";
    const request = try parse(&arena, text, .{});
    try std.testing.expectEqualStrings("abcde", request.body);
}

test "an extension of a chunk with its quotes closed is taken, open quotes and controls are not" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const head = "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n";
    const request = try parse(&arena, head ++ "1;a=\"b\\\"c\";d=\"\t\"\r\nx\r\n0;e=\"\"\r\n\r\n", .{});
    try std.testing.expectEqualStrings("x", request.body);
    for ([_][]const u8{ "1;a=\"\r\nx\r\n0\r\n\r\n", "1;a=\"\\\"\r\nx\r\n0\r\n\r\n", "1;a=\x00\r\nx\r\n0\r\n\r\n" }) |chunk| {
        var text: [128]u8 = undefined;
        try fails(error.BadRequest, try std.fmt.bufPrint(&text, "{s}{s}", .{ head, chunk }), .{});
    }
}

test "a CR before the end of a line is refused" {
    try fails(error.BadRequest, "GET /a\rb HTTP/1.1\r\n\r\n", .{});
    try fails(error.BadRequest, "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n1;a=\rz\r\nx\r\n0\r\n\r\n", .{});
    try fails(error.BadRequest, "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n0\r\nT: a\rb\r\n\r\n", .{});
}

test "nothing to answer when the peer closes" {
    try fails(error.ConnectionClosed, "", .{});
    try fails(error.ConnectionClosed, "GET / HTTP/1.1\r\nHost: h", .{});
}

test "malformed request lines" {
    try fails(error.BadRequest, "GET\r\n\r\n", .{});
    try fails(error.BadRequest, "GET /\r\n\r\n", .{});
    try fails(error.BadRequest, "GET / HTTP/1.1 x\r\n\r\n", .{});
    try fails(error.BadRequest, "GET / HTTP/2\r\n\r\n", .{});
    try fails(error.BadRequest, "GET * HTTP/1.1\r\n\r\n", .{});
    try fails(error.BadRequest, "GET  HTTP/1.1\r\n\r\n", .{});
}

test "a method outside the supported ones" {
    try fails(error.MethodNotAllowed, "TRACE / HTTP/1.1\r\n\r\n", .{});
}

test "malformed fields and escapes" {
    try fails(error.BadRequest, "GET / HTTP/1.1\r\nno colon\r\n\r\n", .{});
    try fails(error.BadRequest, "GET / HTTP/1.1\r\nbad name: v\r\n\r\n", .{});
    try fails(error.BadRequest, "GET /%zz HTTP/1.1\r\n\r\n", .{});
    try fails(error.BadRequest, "GET /%4 HTTP/1.1\r\n\r\n", .{});
}

test "limits on the head" {
    try fails(error.HeadTooLarge, "GET / HTTP/1.1\r\nA: 1\r\nB: 2\r\n\r\n", .{ .max_fields = 1 });
    try fails(error.HeadTooLarge, "GET / HTTP/1.1\r\nA: 1\r\n\r\n", .{ .max_head = 20 });
}

test "limits and errors on the body" {
    try fails(error.BodyTooLarge, "POST / HTTP/1.1\r\nContent-Length: 4\r\n\r\nabcd", .{ .max_body = 3 });
    try fails(error.BadRequest, "POST / HTTP/1.1\r\nContent-Length: x\r\n\r\n", .{});
    try fails(error.BadRequest, "POST / HTTP/1.1\r\nContent-Length: 4\r\n\r\nab", .{});
    try fails(error.BadRequest, "POST / HTTP/1.1\r\nContent-Length: 1\r\nTransfer-Encoding: chunked\r\n\r\n", .{});
    try fails(error.BadRequest, "POST / HTTP/1.1\r\nTransfer-Encoding: gzip\r\n\r\n", .{});
}

test "errors in a chunked body" {
    const head = "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n";
    try fails(error.BadRequest, head ++ "zz\r\n", .{});
    try fails(error.BodyTooLarge, head ++ "4\r\nabcd\r\n0\r\n\r\n", .{ .max_body = 3 });
    try fails(error.ConnectionClosed, head ++ "2\r\nab", .{});
    try fails(error.BadRequest, head ++ "5\r\nab", .{});
    try fails(error.BadRequest, head ++ "2\r\nabXX\r\n0\r\n\r\n", .{});
    try fails(error.ConnectionClosed, head ++ "2\r\nab\r\n", .{});
}

test "a body takes memory as it arrives, not as it is announced" {
    const announced = [_][]const u8{
        "POST / HTTP/1.1\r\nContent-Length: 900000\r\n\r\nab",
        "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\ndbba0\r\nab",
    };
    var memory: [160 * 1024]u8 = undefined;
    for (announced) |text| {
        var fixed = std.heap.FixedBufferAllocator.init(&memory);
        var reader = std.Io.Reader.fixed(text);
        try std.testing.expectError(error.BadRequest, parser.readRequest(fixed.allocator(), &reader, .{}));
    }
}

test "a body longer than the first piece comes whole" {
    const size = 300_000;
    const text = try std.testing.allocator.alloc(u8, size);
    defer std.testing.allocator.free(text);
    for (text, 0..) |*byte, i| byte.* = @truncate(i / 7);
    const sent = try std.mem.concat(std.testing.allocator, u8, &.{ "POST / HTTP/1.1\r\nContent-Length: 300000\r\n\r\n", text });
    defer std.testing.allocator.free(sent);
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const request = try parse(&arena, sent, .{});
    try std.testing.expectEqualSlices(u8, text, request.body);
}

fn largeUploads(method: []const u8, path: []const u8) ?usize {
    return if (std.mem.eql(u8, method, "POST") and std.mem.eql(u8, path, "/upload")) 8 else null;
}

test "a route may take a body larger than the others" {
    const limits: http.Limits = .{ .max_body = 3, .body_of = largeUploads };
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const request = try parse(&arena, "POST /upload?a=1 HTTP/1.1\r\nContent-Length: 5\r\n\r\nabcde", limits);
    try std.testing.expectEqualStrings("abcde", request.body);
    try fails(error.BodyTooLarge, "POST /upload HTTP/1.1\r\nContent-Length: 9\r\n\r\nabcdefghi", limits);
    try fails(error.BodyTooLarge, "PUT /upload HTTP/1.1\r\nContent-Length: 5\r\n\r\nabcde", limits);
    try fails(error.BodyTooLarge, "POST /other HTTP/1.1\r\nContent-Length: 5\r\n\r\nabcde", limits);
}

test "out of memory is reported, not hidden" {
    var reader = std.Io.Reader.fixed("GET /a?b=c HTTP/1.1\r\nA: 1\r\n\r\n");
    try std.testing.expectError(error.OutOfMemory, parser.readRequest(std.testing.failing_allocator, &reader, .{}));
}

test "every failure maps to its status, or to silence" {
    try std.testing.expectEqual(400, parser.statusOf(error.BadRequest).?.code());
    try std.testing.expectEqual(405, parser.statusOf(error.MethodNotAllowed).?.code());
    try std.testing.expectEqual(431, parser.statusOf(error.HeadTooLarge).?.code());
    try std.testing.expectEqual(413, parser.statusOf(error.BodyTooLarge).?.code());
    try std.testing.expectEqual(null, parser.statusOf(error.ConnectionClosed));
    try std.testing.expectEqual(null, parser.statusOf(error.ReadFailed));
    try std.testing.expectEqual(null, parser.statusOf(error.OutOfMemory));
}

test "reader failures map to parse errors" {
    const lines = @import("protocol/http/wire/lines.zig");
    try std.testing.expectEqual(error.ConnectionClosed, lines.mapRead(error.EndOfStream));
    try std.testing.expectEqual(error.ReadFailed, lines.mapRead(error.ReadFailed));
    try std.testing.expectEqual(error.HeadTooLarge, lines.mapRead(error.StreamTooLong));
    try std.testing.expectEqual(error.BadRequest, lines.mapBody(error.EndOfStream));
    try std.testing.expectEqual(error.ReadFailed, lines.mapBody(error.ReadFailed));
    try std.testing.expectEqual(error.BadRequest, lines.mapHeader(error.InvalidHeader));
    try std.testing.expectEqual(error.OutOfMemory, lines.mapHeader(error.OutOfMemory));
}

test "query and escapes decode on their own" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const targets = @import("protocol/http/message/target.zig");
    const query = try targets.parseQuery(arena.allocator(), "a=1&&b=%7e");
    try std.testing.expectEqual(2, query.len);
    try std.testing.expectEqualStrings("~", query[1].value);
    try std.testing.expectEqualStrings("a+b", try targets.decode(arena.allocator(), "a+b", false));
}

test "a length with a sign, an underline or another beside it is refused: a proxy may read it otherwise" {
    const post = "POST / HTTP/1.1\r\n";
    try fails(error.BadRequest, post ++ "Content-Length: +2\r\n\r\nab", .{});
    try fails(error.BadRequest, post ++ "Content-Length: 1_0\r\n\r\n0123456789", .{});
    try fails(error.BadRequest, post ++ "Content-Length: -0\r\n\r\n", .{});
    try fails(error.BadRequest, post ++ "Content-Length: 2\r\nContent-Length: 2\r\n\r\nab", .{});
    try fails(error.BadRequest, post ++ "Transfer-Encoding: chunked\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n", .{});
    try fails(error.BadRequest, post ++ "Transfer-Encoding: chunked\r\n\r\n+2\r\nab\r\n0\r\n\r\n", .{});
    try fails(error.BadRequest, "GET /%+4 HTTP/1.1\r\n\r\n", .{});
}

test "the extensions of the chunks and the trailers are limited together" {
    const head = "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n";
    const text = try std.testing.allocator.alloc(u8, 60_000);
    defer std.testing.allocator.free(text);
    for ([_][]const u8{ "1;abcdefgh\r\nx\r\n", "000000000000000000000000001\r\nx\r\n" }) |chunk| {
        var out = std.Io.Writer.fixed(text);
        try out.writeAll(head);
        while (out.end + chunk.len < text.len) try out.writeAll(chunk);
        try fails(error.HeadTooLarge, out.buffered(), .{});
    }
    var out = std.Io.Writer.fixed(text);
    try out.writeAll(head ++ "0\r\n");
    while (out.end + 6 < text.len) try out.writeAll("a: b\r\n");
    try fails(error.HeadTooLarge, out.buffered(), .{});
}

test "a line that ends in LF alone is refused, wherever it stands" {
    try fails(error.BadRequest, "GET / HTTP/1.1\n\r\n", .{});
    try fails(error.BadRequest, "GET / HTTP/1.1\r\nhost: a\n\r\n", .{});
    try fails(error.BadRequest, "GET / HTTP/1.1\r\n\n", .{});
    const head = "POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n";
    try fails(error.BadRequest, head ++ "2\nab\r\n0\r\n\r\n", .{});
    try fails(error.BadRequest, head ++ "2\r\nab\n0\r\n\r\n", .{});
    try fails(error.BadRequest, head ++ "0\r\n\n", .{});
}
