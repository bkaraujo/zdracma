const std = @import("std");
const testing = std.testing;

const calls = @import("protocol/http/call.zig");
const http1 = @import("protocol/http/http1_client.zig");

const limits: @import("protocol/http/parser.zig").Limits = .{};

fn written(call: calls.Call) ![]u8 {
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    errdefer out.deinit();
    try http1.writeCall(&out.writer, "api:8080", call);
    return out.toOwnedSlice();
}

fn read(arena: std.mem.Allocator, text: []const u8, head_only: bool) http1.Error!http1.Answer {
    var reader = std.Io.Reader.fixed(text);
    return http1.readReply(arena, &reader, limits, head_only);
}

test "a call goes out with its host, its fields and the length of its body" {
    const post = try written(.{
        .method = .post,
        .path = "/ledgers/7/changes?x=1",
        .headers = &.{ .{ .name = "Content-Type", .value = "application/x-protobuf" }, .{ .name = "Host", .value = "other" } },
        .body = "abc",
    });
    defer testing.allocator.free(post);
    try testing.expectEqualStrings(
        "POST /ledgers/7/changes?x=1 HTTP/1.1\r\nhost: api:8080\r\nContent-Type: application/x-protobuf\r\ncontent-length: 3\r\n\r\nabc",
        post,
    );
    const get = try written(.{ .method = .get, .path = "/me" });
    defer testing.allocator.free(get);
    try testing.expectEqualStrings("GET /me HTTP/1.1\r\nhost: api:8080\r\n\r\n", get);
    const delete = try written(.{ .method = .delete, .path = "/a", .body = "z" });
    defer testing.allocator.free(delete);
    try testing.expectEqualStrings("DELETE /a HTTP/1.1\r\nhost: api:8080\r\ncontent-length: 1\r\n\r\nz", delete);
}

test "a path or a field that would break the head is refused" {
    var buffer: [256]u8 = undefined;
    var out = std.Io.Writer.fixed(&buffer);
    try testing.expectError(error.InvalidCall, http1.writeCall(&out, "h", .{ .method = .get, .path = "" }));
    try testing.expectError(error.InvalidCall, http1.writeCall(&out, "h", .{ .method = .get, .path = "me" }));
    try testing.expectError(error.InvalidCall, http1.writeCall(&out, "h", .{ .method = .get, .path = "/a b" }));
    try testing.expectError(error.InvalidCall, http1.writeCall(&out, "h\r\nx: y", .{ .method = .get, .path = "/" }));
    const bad = [_]@import("protocol/http/headers.zig").Entry{.{ .name = "x", .value = "a\r\nb" }};
    try testing.expectError(error.InvalidCall, http1.writeCall(&out, "h", .{ .method = .get, .path = "/", .headers = &bad }));
    var small: [4]u8 = undefined;
    var tight = std.Io.Writer.fixed(&small);
    try testing.expectError(error.WriteFailed, http1.writeCall(&tight, "h", .{ .method = .get, .path = "/" }));
}

test "a reply has its status, its fields and its body, sized or chunked" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const sized = try read(arena.allocator(), "HTTP/1.1 201 Created\r\nContent-Type: text/plain\r\nContent-Length: 2\r\n\r\nok", false);
    try testing.expectEqual(201, sized.reply.status.code());
    try testing.expectEqualStrings("text/plain", sized.reply.header("content-type").?);
    try testing.expectEqualStrings("ok", sized.reply.body);
    try testing.expect(sized.keep);
    const chunked = try read(arena.allocator(), "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nab\r\n1\r\nc\r\n0\r\n\r\n", false);
    try testing.expectEqualStrings("abc", chunked.reply.body);
    try testing.expect(chunked.keep);
    const closing = try read(arena.allocator(), "HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: 1\r\n\r\nx", false);
    try testing.expect(!closing.keep);
    // Without a length the body runs to the end of the connection: not reused.
    const unframed = try read(arena.allocator(), "HTTP/1.1 200 OK\r\n\r\nto the end", false);
    try testing.expectEqualStrings("to the end", unframed.reply.body);
    try testing.expect(!unframed.keep);
    const empty = try read(arena.allocator(), "HTTP/1.1 204 No Content\r\n\r\n", false);
    try testing.expectEqualStrings("", empty.reply.body);
    try testing.expect(empty.keep);
    const head = try read(arena.allocator(), "HTTP/1.1 200 OK\r\nContent-Length: 9\r\nConnection: Close\r\n\r\n", true);
    try testing.expectEqualStrings("", head.reply.body);
    try testing.expect(!head.keep);
    const informed = try read(arena.allocator(), "HTTP/1.1 100 Continue\r\n\r\nHTTP/1.0 200 OK\r\nContent-Length: 0\r\n\r\n", false);
    try testing.expectEqual(200, informed.reply.status.code());
}

test "what is not a reply of HTTP/1.1, or does not fit the limits, is refused" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectError(error.BadResponse, read(a, "HTTP/2 200 OK\r\n\r\n", false));
    try testing.expectError(error.BadResponse, read(a, "HTTP/1.1\r\n\r\n", false));
    try testing.expectError(error.BadResponse, read(a, "HTTP/1.1 20 OK\r\n\r\n", false));
    try testing.expectError(error.BadResponse, read(a, "HTTP/1.1 2x0 OK\r\n\r\n", false));
    try testing.expectError(error.BadResponse, read(a, "HTTP/1.1 999 Odd\r\n\r\n", false));
    try testing.expectError(error.BadResponse, read(a, "HTTP/1.1 200 OK\r\nno colon\r\n\r\n", false));
    try testing.expectError(error.BadResponse, read(a, "HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\nab", false));
    try testing.expectError(error.ConnectionClosed, read(a, "", false));
    var reader = std.Io.Reader.fixed("HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nabc");
    try testing.expectError(error.BodyTooLarge, http1.readReply(a, &reader, .{ .max_body = 2 }, false));
    var long = std.Io.Reader.fixed("HTTP/1.1 200 OK\r\nX-A: 1\r\n\r\n");
    try testing.expectError(error.HeadTooLarge, http1.readReply(a, &long, .{ .max_head = 20 }, false));
    var failing = std.Io.Reader.failing;
    try testing.expectError(error.ReadFailed, http1.readReply(a, &failing, limits, false));
}

/// A stream that fails once `reader` has given what it holds.
const Cut = struct {
    held: [64]u8 = undefined,

    fn reader(self: *Cut, text: []const u8) std.Io.Reader {
        @memcpy(self.held[0..text.len], text);
        return .{ .vtable = std.Io.Reader.failing.vtable, .buffer = &self.held, .seek = 0, .end = text.len };
    }
};

test "a body that runs to the end of the connection keeps to the limit, and is not taken for whole when it is cut" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const text = "HTTP/1.1 200 OK\r\n\r\nabc";
    var long = std.Io.Reader.fixed(text);
    try testing.expectError(error.BodyTooLarge, http1.readReply(arena.allocator(), &long, .{ .max_body = 2 }, false));
    var held: Cut = .{};
    var cut = held.reader(text);
    try testing.expectError(error.ReadFailed, http1.readReply(arena.allocator(), &cut, limits, false));
    var whole = std.Io.Reader.fixed(text);
    try testing.expectError(error.OutOfMemory, http1.readReply(testing.failing_allocator, &whole, limits, false));
}

test "without memory the reply is not read" {
    var index: usize = 0;
    while (true) : (index += 1) {
        var arena = std.heap.ArenaAllocator.init(testing.allocator);
        defer arena.deinit();
        var failing = testing.FailingAllocator.init(arena.allocator(), .{ .fail_index = index });
        const answer = read(failing.allocator(), "HTTP/1.1 200 OK\r\nX-A: 1\r\nContent-Length: 2\r\n\r\nok", false) catch |err| {
            try testing.expectEqual(error.OutOfMemory, err);
            continue;
        };
        try testing.expectEqualStrings("ok", answer.reply.body);
        break;
    }
}

test "an exchange writes the call and reads its reply" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var reader = std.Io.Reader.fixed("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nhi");
    var out = std.Io.Writer.Allocating.init(testing.allocator);
    defer out.deinit();
    const answer = try http1.exchange(arena.allocator(), &reader, &out.writer, "h", .{ .method = .head, .path = "/" }, limits);
    try testing.expectEqualStrings("", answer.reply.body);
    try testing.expect(std.mem.startsWith(u8, out.written(), "HEAD / HTTP/1.1\r\n"));
}
