const std = @import("std");

const http = @import("protocol/http.zig");

fn arenaOf() std.heap.ArenaAllocator {
    return std.heap.ArenaAllocator.init(std.testing.allocator);
}

test "status carries code and reason; custom codes are range checked" {
    try std.testing.expectEqual(404, http.Status.not_found.code());
    try std.testing.expectEqualStrings("Not Found", http.Status.not_found.reason());
    try std.testing.expectEqual(299, http.Status.custom(299).?.code());
    try std.testing.expectEqualStrings("", http.Status.custom(299).?.reason());
    try std.testing.expectEqual(null, http.Status.custom(99));
    try std.testing.expectEqual(null, http.Status.custom(600));
}

test "every named status has a reason" {
    for (std.enums.values(http.Status)) |status| try std.testing.expect(status.reason().len > 0);
}

test "only 1xx, 204 and 304 have no body" {
    try std.testing.expect(http.Status.ok.hasBody());
    try std.testing.expect(!http.Status.no_content.hasBody());
    try std.testing.expect(!http.Status.not_modified.hasBody());
    try std.testing.expect(!http.Status.custom(101).?.hasBody());
}

test "methods parse in upper case only" {
    try std.testing.expectEqual(http.Method.get, http.Method.parse("GET").?);
    try std.testing.expectEqual(http.Method.options, http.Method.parse("OPTIONS").?);
    try std.testing.expectEqual(null, http.Method.parse("get"));
    try std.testing.expectEqual(null, http.Method.parse("TRACE"));
    try std.testing.expect(http.Method.head.headOnly());
    try std.testing.expect(!http.Method.get.headOnly());
}

test "media types: charset on text, bare otherwise, parsed back ignoring parameters and case" {
    try std.testing.expectEqualStrings("application/json; charset=UTF-8", http.MediaType.application_json.contentType());
    try std.testing.expectEqualStrings("multipart/form-data", http.MediaType.multipart_form_data.contentType());
    for (std.enums.values(http.MediaType)) |media| {
        try std.testing.expectEqual(media, http.MediaType.fromContentType(media.contentType()).?);
    }
    try std.testing.expectEqual(http.MediaType.text_html, http.MediaType.fromContentType(" TEXT/HTML ;charset=x").?);
    try std.testing.expectEqual(null, http.MediaType.fromContentType("image/png"));
}

test "headers: lower case names, first value wins, set replaces" {
    var arena = arenaOf();
    defer arena.deinit();
    const a = arena.allocator();
    var headers: http.Headers = .{};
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
    var headers: http.Headers = .{};
    try std.testing.expectError(error.InvalidHeader, headers.add(arena.allocator(), "X-A", "v\r\nX-B: w"));
    try std.testing.expectError(error.InvalidHeader, headers.add(arena.allocator(), "", "v"));
    try std.testing.expectError(error.InvalidHeader, headers.set(arena.allocator(), "bad name", "v"));
    try std.testing.expectError(error.OutOfMemory, headers.add(std.testing.failing_allocator, "a", "b"));
}

fn rendered(arena: std.mem.Allocator, value: http.Cookie) ![]const u8 {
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
        try rendered(a, http.Cookie.session("SID", "t")),
    );
    try std.testing.expectEqualStrings(
        "SID=; Path=/; Max-Age=0; HttpOnly; Secure; SameSite=Strict",
        try rendered(a, http.Cookie.expired("SID")),
    );
    const plain: http.Cookie = .{ .name = "a", .value = "b", .http_only = false, .secure = false, .same_site = .lax };
    try std.testing.expectEqualStrings("a=b; Path=/; SameSite=Lax", try rendered(a, plain));
    const open: http.Cookie = .{ .name = "a", .value = "b", .http_only = false, .secure = false, .same_site = .none };
    try std.testing.expectEqualStrings("a=b; Path=/; SameSite=None", try rendered(a, open));
    const bare: http.Cookie = .{ .name = "a", .value = "b", .http_only = false, .secure = false, .same_site = null };
    try std.testing.expectEqualStrings("a=b; Path=/", try rendered(a, bare));
}

test "cookies refuse CR, LF and semicolon, and an empty name" {
    var arena = arenaOf();
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectError(error.InvalidCookie, rendered(a, http.Cookie.session("a;b", "v")));
    try std.testing.expectError(error.InvalidCookie, rendered(a, http.Cookie.session("a", "v\n")));
    try std.testing.expectError(error.InvalidCookie, rendered(a, http.Cookie.session("", "v")));
    var bad_path = http.Cookie.session("a", "v");
    bad_path.path = "/;x";
    try std.testing.expectError(error.InvalidCookie, rendered(a, bad_path));
}

test "a request cookie is found by name" {
    const cookie_mod = @import("protocol/http/message/cookie.zig");
    try std.testing.expectEqualStrings("2", cookie_mod.find("a=1; b=2", "b").?);
    try std.testing.expectEqual(null, cookie_mod.find("a=1; flag; c=3", "d"));
}

test "request: parameters, headers, cookies and media type" {
    var arena = arenaOf();
    defer arena.deinit();
    const a = arena.allocator();
    var request: http.Request = .{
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
    try std.testing.expectEqual(http.MediaType.application_json, request.mediaType().?);
    try std.testing.expectEqualStrings("a=1", request.header("COOKIE").?);
}

test "response builders" {
    var arena = arenaOf();
    defer arena.deinit();
    const a = arena.allocator();
    var response = http.Response.init(.created, "x");
    try response.mediaType(a, .text_plain);
    try response.header(a, "Cache-Control", "no-store");
    try response.cookie(a, http.Cookie.session("A", "1"));
    try response.cookie(a, http.Cookie.expired("B"));
    try std.testing.expectEqual(4, response.headers.count());
    try std.testing.expectError(error.InvalidHeader, response.cookie(a, http.Cookie.session("a;", "1")));
    try std.testing.expectError(error.OutOfMemory, response.cookie(std.testing.failing_allocator, http.Cookie.session("a", "1")));
    try std.testing.expectEqual(http.Status.no_content, http.Response.noContent().status);
}
