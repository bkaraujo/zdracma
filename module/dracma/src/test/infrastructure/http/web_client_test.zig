const std = @import("std");
const expect = std.testing.expect;
const equalText = std.testing.expectEqualStrings;

const message = @import("commons/protocol/http/message.zig");
const server_mod = @import("commons/protocol/http/server.zig");
const web_client = @import("infrastructure/http/server/web_client.zig");

fn api(_: ?*anyopaque, _: std.mem.Allocator, _: *message.Request) anyerror!message.Response {
    return message.Response.init(.ok, "api");
}

/// The body of the answer to a raw request, through the web client and then a stand-in for the API.
fn body(arena: std.mem.Allocator, text: []const u8) ![]const u8 {
    var served = web_client.of(null);
    const filters = [_]server_mod.Filter{served.filter()};
    var server = server_mod.Server.init(std.testing.allocator, std.testing.io, .{ .handler = .{ .call = api }, .filters = &filters });
    var out = std.Io.Writer.Allocating.init(arena);
    var reader = std.Io.Reader.fixed(text);
    _ = try server.exchange(arena, &reader, &out.writer);
    const head_end = std.mem.find(u8, out.written(), "\r\n\r\n") orelse return error.NoHead;
    return out.written()[head_end + 4 ..];
}

test "the binary carries the files of the web client, sorted, each with its tag" {
    try expect(web_client.files.len >= 4);
    for (web_client.files[1..], 0..) |file, previous| {
        try expect(std.mem.order(u8, web_client.files[previous].name, file.name) == .lt);
    }
    for (web_client.files) |file| {
        try expect(file.bytes.len > 0);
        try equalText("\"", file.etag[0..1]);
        try std.testing.expectEqual(34, file.etag.len);
    }
}

test "the server hands the page at the address of a screen, and the scripts under /static" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const page = try body(arena.allocator(), "GET /extrato HTTP/1.1\r\n\r\n");
    try expect(std.mem.find(u8, page, "/static/jquery-3.7.1.min.js") != null);
    try expect(std.mem.find(u8, page, "/static/app.js") != null);
    try equalText(page, try body(arena.allocator(), "GET / HTTP/1.1\r\n\r\n"));
    const jquery = try body(arena.allocator(), "GET /static/jquery-3.7.1.min.js HTTP/1.1\r\n\r\n");
    try expect(std.mem.startsWith(u8, jquery, "/*! jQuery v3.7.1"));
}

test "the API is not the web client's" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try equalText("api", try body(arena.allocator(), "GET /api/v1/ledgers HTTP/1.1\r\n\r\n"));
    try equalText("api", try body(arena.allocator(), "POST /api/v1/sessions HTTP/1.1\r\ncontent-length: 0\r\n\r\n"));
}
