const std = @import("std");
const testing = std.testing;

const http = @import("protocol/http.zig");
const Field = @import("protocol/http2/hpack/types.zig").Field;
const translate = @import("protocol/http2/server/fields.zig");
const types = @import("protocol/http2/server/types.zig");

const base = [_]Field{ .{ .name = ":method", .value = "POST" }, .{ .name = ":scheme", .value = "https" }, .{ .name = ":path", .value = "/a/?q=1" } };

fn build(arena: std.mem.Allocator, extra: []const Field, body: []const u8) types.RequestError!http.Request {
    const all = try std.mem.concat(arena, Field, &.{ &base, extra });
    return translate.request(arena, all, body, .{});
}

test "the pseudo-fields make the request; the authority is the host; cookies come together" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const request = try build(arena.allocator(), &.{
        .{ .name = ":authority", .value = "example.com" }, .{ .name = "cookie", .value = "a=1" },
        .{ .name = "cookie", .value = "b=2" },             .{ .name = "te", .value = "trailers" },
        .{ .name = "content-length", .value = "2" },
    }, "hi");
    try testing.expectEqual(.post, request.method);
    try testing.expectEqualStrings("/a", request.path);
    try testing.expectEqualStrings("1", request.parameter("q").?);
    try testing.expectEqualStrings("example.com", request.header("host").?);
    try testing.expectEqualStrings("a=1; b=2", request.header("cookie").?);
    try testing.expectEqualStrings("hi", request.body);
}

test "a host the client sent stays; with no authority and no cookie there are none" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const kept = try build(arena.allocator(), &.{ .{ .name = ":authority", .value = "b" }, .{ .name = "host", .value = "a" } }, "");
    try testing.expectEqualStrings("a", kept.header("host").?);
    const bare = try build(arena.allocator(), &.{}, "");
    try testing.expect(bare.header("host") == null);
    try testing.expect(bare.header("cookie") == null);
}

test "malformed requests" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const malformed = [_][]const Field{
        &.{.{ .name = ":status", .value = "200" }},
        &.{.{ .name = ":path", .value = "/b" }},
        &.{ .{ .name = "x", .value = "1" }, .{ .name = ":authority", .value = "a" } },
        &.{.{ .name = "X-Up", .value = "1" }},
        &.{.{ .name = "connection", .value = "close" }},
        &.{.{ .name = "te", .value = "gzip" }},
        &.{.{ .name = "bad name", .value = "1" }},
        &.{.{ .name = "content-length", .value = "x" }},
        &.{.{ .name = "content-length", .value = "3" }},
        &.{.{ .name = "content-length", .value = "+0" }},
        &.{ .{ .name = "content-length", .value = "0" }, .{ .name = "content-length", .value = "0" } },
    };
    for (malformed) |extra| try testing.expectError(error.Malformed, build(a, extra, ""));
    try testing.expectError(error.Malformed, translate.request(a, &.{ base[1], base[2] }, "", .{}));
    try testing.expectError(error.Malformed, translate.request(a, &.{ base[0], base[1] }, "", .{}));
    try testing.expectError(error.Malformed, translate.request(a, &.{ base[0], base[2] }, "", .{}));
}

test "answers the request gets without the handler" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const trace = [_]Field{ .{ .name = ":method", .value = "TRACE" }, base[1], base[2] };
    try testing.expectError(error.MethodNotAllowed, translate.request(a, &trace, "", .{}));
    const bad_path = [_]Field{ base[0], base[1], .{ .name = ":path", .value = "/%zz" } };
    try testing.expectError(error.BadRequest, translate.request(a, &bad_path, "", .{}));
    try testing.expectError(error.HeadTooLarge, translate.request(a, &base, "", .{ .max_fields = 2 }));
    try testing.expectError(error.HeadTooLarge, translate.request(a, &base, "", .{ .max_head = 50 }));
    var failing = std.testing.FailingAllocator.init(a, .{ .fail_index = 0 });
    try testing.expectError(error.OutOfMemory, translate.request(failing.allocator(), &base, "", .{}));
    var on_header = std.testing.FailingAllocator.init(a, .{ .fail_index = 0 });
    try testing.expectError(error.OutOfMemory, translate.request(on_header.allocator(), &.{ base[0], base[1], .{ .name = ":path", .value = "/" }, .{ .name = "x", .value = "1" } }, "", .{}));
}

test "the fields of a response: status first, no fields of the connection, the length when there is a body" {
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    var response = http.Response.init(.created, "abc");
    try response.header(arena.allocator(), "connection", "keep-alive");
    try response.header(arena.allocator(), "content-length", "99");
    try response.header(arena.allocator(), "x-a", "1");
    const list = try translate.ofResponse(arena.allocator(), &response, 3);
    try testing.expectEqual(@as(usize, 3), list.len);
    try testing.expectEqualStrings(":status", list[0].name);
    try testing.expectEqualStrings("201", list[0].value);
    try testing.expectEqualStrings("x-a", list[1].name);
    try testing.expectEqualStrings("3", list[2].value);
    const empty = http.Response.noContent();
    try testing.expectEqual(@as(usize, 1), (try translate.ofResponse(arena.allocator(), &empty, 0)).len);
}
