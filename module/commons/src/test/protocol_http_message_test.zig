const std = @import("std");

const cookie_mod = @import("protocol/http/cookie.zig");
const headers_mod = @import("protocol/http/headers.zig");
const media_type_mod = @import("protocol/http/media_type.zig");
const MediaType = media_type_mod.MediaType;
const message = @import("protocol/http/message.zig");
const status_mod = @import("protocol/http/status.zig");
const Status = status_mod.Status;

fn arenaOf() std.heap.ArenaAllocator {
    return std.heap.ArenaAllocator.init(std.testing.allocator);
}

test "status carries code and reason; custom codes are range checked" {
    try std.testing.expectEqual(404, Status.not_found.code());
    try std.testing.expectEqualStrings("Not Found", Status.not_found.reason());
    try std.testing.expectEqual(299, Status.custom(299).?.code());
    try std.testing.expectEqualStrings("", Status.custom(299).?.reason());
    try std.testing.expectEqual(null, Status.custom(99));
    try std.testing.expectEqual(null, Status.custom(600));
}

test "every named status has a reason" {
    for (std.enums.values(Status)) |status| try std.testing.expect(status.reason().len > 0);
}

test "only 1xx, 204 and 304 have no body" {
    try std.testing.expect(Status.ok.hasBody());
    try std.testing.expect(!Status.no_content.hasBody());
    try std.testing.expect(!Status.not_modified.hasBody());
    try std.testing.expect(!Status.custom(101).?.hasBody());
}

test "methods parse in upper case only" {
    const method_mod = @import("protocol/http/method.zig");
    const Method = method_mod.Method;
    try std.testing.expectEqual(Method.get, Method.parse("GET").?);
    try std.testing.expectEqual(Method.options, Method.parse("OPTIONS").?);
    try std.testing.expectEqual(null, Method.parse("get"));
    try std.testing.expectEqual(null, Method.parse("TRACE"));
    try std.testing.expect(Method.head.headOnly());
    try std.testing.expect(!Method.get.headOnly());
}

test "media types: charset on text, bare otherwise, parsed back ignoring parameters and case" {
    try std.testing.expectEqualStrings("application/json; charset=UTF-8", MediaType.application_json.contentType());
    try std.testing.expectEqualStrings("multipart/form-data", MediaType.multipart_form_data.contentType());
    for (std.enums.values(MediaType)) |media| {
        try std.testing.expectEqual(media, MediaType.fromContentType(media.contentType()).?);
    }
    try std.testing.expectEqual(MediaType.text_html, MediaType.fromContentType(" TEXT/HTML ;charset=x").?);
    try std.testing.expectEqual(null, MediaType.fromContentType("image/png"));
}

test "headers: lower case names, first value wins, set replaces" {
    var arena = arenaOf();
    defer arena.deinit();
    const a = arena.allocator();
    var headers: headers_mod.Headers = .{};
    try headers.add(a, "X-One", "1");
    try headers.add(a, "x-one", "2");
    try headers.add(a, "X-Two", "x");
    try std.testing.expectEqualStrings("1", headers.get("X-ONE").?);
    try std.testing.expectEqualStrings("x-one", headers.entries.items[0].name);
    try headers.set(a, "X-One", "3");
    try std.testing.expectEqual(2, headers.count());
    try std.testing.expectEqualStrings("3", headers.get("x-one").?);
    try headers.set(a, "x-new", "n");
    try std.testing.expectEqual(3, headers.count());
    try std.testing.expectEqual(null, headers.get("absent"));
}

test "headers refuse injection and bad names" {
    var arena = arenaOf();
    defer arena.deinit();
    var headers: headers_mod.Headers = .{};
    try std.testing.expectError(error.InvalidHeader, headers.add(arena.allocator(), "X-A", "v\r\nX-B: w"));
    try std.testing.expectError(error.InvalidHeader, headers.add(arena.allocator(), "", "v"));
    try std.testing.expectError(error.InvalidHeader, headers.set(arena.allocator(), "bad name", "v"));
    try std.testing.expectError(error.OutOfMemory, headers.add(std.testing.failing_allocator, "a", "b"));
}

fn rendered(arena: std.mem.Allocator, value: cookie_mod.Cookie) ![]const u8 {
    var out = std.Io.Writer.Allocating.init(arena);
    try value.render(&out.writer);
    return out.written();
}

test "cookies: session, expired, every attribute" {
    var arena = arenaOf();
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings(
        "SID=t; Path=/; HttpOnly; Secure; SameSite=Strict",
        try rendered(a, cookie_mod.Cookie.session("SID", "t")),
    );
    try std.testing.expectEqualStrings(
        "SID=; Path=/; Max-Age=0; HttpOnly; Secure; SameSite=Strict",
        try rendered(a, cookie_mod.Cookie.expired("SID")),
    );
    const plain: cookie_mod.Cookie = .{ .name = "a", .value = "b", .http_only = false, .secure = false, .same_site = .lax };
    try std.testing.expectEqualStrings("a=b; Path=/; SameSite=Lax", try rendered(a, plain));
    const open: cookie_mod.Cookie = .{ .name = "a", .value = "b", .http_only = false, .secure = false, .same_site = .none };
    try std.testing.expectEqualStrings("a=b; Path=/; SameSite=None", try rendered(a, open));
    const bare: cookie_mod.Cookie = .{ .name = "a", .value = "b", .http_only = false, .secure = false, .same_site = null };
    try std.testing.expectEqualStrings("a=b; Path=/", try rendered(a, bare));
}

test "cookies refuse CR, LF and semicolon, and an empty name" {
    var arena = arenaOf();
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectError(error.InvalidCookie, rendered(a, cookie_mod.Cookie.session("a;b", "v")));
    try std.testing.expectError(error.InvalidCookie, rendered(a, cookie_mod.Cookie.session("a", "v\n")));
    try std.testing.expectError(error.InvalidCookie, rendered(a, cookie_mod.Cookie.session("", "v")));
    var bad_path = cookie_mod.Cookie.session("a", "v");
    bad_path.path = "/;x";
    try std.testing.expectError(error.InvalidCookie, rendered(a, bad_path));
}

test "a request cookie is found by name" {
    try std.testing.expectEqualStrings("2", cookie_mod.find("a=1; b=2", "b").?);
    try std.testing.expectEqual(null, cookie_mod.find("a=1; flag; c=3", "d"));
}

test "request: parameters, headers, cookies and media type" {
    var arena = arenaOf();
    defer arena.deinit();
    const a = arena.allocator();
    var request: message.Request = .{
        .method = .get,
        .path = "/",
        .query = &.{ .{ .name = "q", .value = "1" }, .{ .name = "q", .value = "2" } },
    };
    try std.testing.expectEqualStrings("2", request.parameter("q").?);
    try std.testing.expectEqual(null, request.parameter("z"));
    try std.testing.expectEqual(null, request.cookie("a"));
    try std.testing.expectEqual(null, request.mediaType());
    try request.headers.add(a, "Cookie", "a=1");
    try request.headers.add(a, "Content-Type", "application/json; charset=utf-8");
    try std.testing.expectEqualStrings("1", request.cookie("a").?);
    try std.testing.expectEqual(MediaType.application_json, request.mediaType().?);
    try std.testing.expectEqualStrings("a=1", request.header("COOKIE").?);
}

test "response builders" {
    var arena = arenaOf();
    defer arena.deinit();
    const a = arena.allocator();
    var response = message.Response.init(.created, "x");
    try response.mediaType(a, .text_plain);
    try response.header(a, "Cache-Control", "no-store");
    try response.cookie(a, cookie_mod.Cookie.session("A", "1"));
    try response.cookie(a, cookie_mod.Cookie.expired("B"));
    try std.testing.expectEqual(4, response.headers.count());
    try std.testing.expectError(error.InvalidHeader, response.cookie(a, cookie_mod.Cookie.session("a;", "1")));
    try std.testing.expectError(error.OutOfMemory, response.cookie(std.testing.failing_allocator, cookie_mod.Cookie.session("a", "1")));
    try std.testing.expectEqual(Status.no_content, message.Response.noContent().status);
}
