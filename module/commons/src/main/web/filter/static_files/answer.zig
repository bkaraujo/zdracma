//! The answer that carries a file: its headers, or the 304 of one the browser already has.
const std = @import("std");
const Allocator = std.mem.Allocator;

const http = @import("protocol/http.zig");
const types = @import("web/filter/static_files/types.zig");

pub fn answer(arena: Allocator, request: *const http.Request, name: []const u8, file: types.StaticFile) !http.Response {
    const unchanged = matches(request.header("if-none-match"), file.etag);
    var out = http.Response.init(if (unchanged) .not_modified else .ok, if (unchanged) "" else file.bytes);
    try out.header(arena, "etag", file.etag);
    try out.header(arena, "cache-control", "no-cache");
    if (unchanged) return out;
    try out.header(arena, "content-type", contentType(name));
    try out.header(arena, "x-content-type-options", "nosniff");
    if (std.mem.endsWith(u8, name, ".html")) try out.header(arena, "content-security-policy", types.content_security_policy);
    return out;
}

/// Whether the tags of `If-None-Match` (a list, or `*`) hold `etag`.
pub fn matches(header: ?[]const u8, etag: []const u8) bool {
    const value = header orelse return false;
    var tags = std.mem.splitScalar(u8, value, ',');
    while (tags.next()) |raw| {
        const each = std.mem.trim(u8, raw, " \t");
        const bare = if (std.mem.startsWith(u8, each, "W/")) each[2..] else each;
        if (std.mem.eql(u8, bare, "*") or std.mem.eql(u8, bare, etag)) return true;
    }
    return false;
}

/// The `Content-Type` of each extension served.
const content_types = [_]struct { []const u8, []const u8 }{
    .{ ".html", "text/html; charset=UTF-8" },
    .{ ".css", "text/css; charset=UTF-8" },
    .{ ".js", "text/javascript; charset=UTF-8" },
    .{ ".json", "application/json; charset=UTF-8" },
    .{ ".webmanifest", "application/manifest+json" },
    .{ ".txt", "text/plain; charset=UTF-8" },
    .{ ".svg", "image/svg+xml" },
    .{ ".png", "image/png" },
    .{ ".ico", "image/x-icon" },
    .{ ".ttf", "font/ttf" },
    .{ ".woff2", "font/woff2" },
};

/// The `Content-Type` of `name`, by its extension; bytes with no known type are `application/octet-stream`.
pub fn contentType(name: []const u8) []const u8 {
    for (content_types) |entry| {
        if (std.mem.endsWith(u8, name, entry[0])) return entry[1];
    }
    return "application/octet-stream";
}
