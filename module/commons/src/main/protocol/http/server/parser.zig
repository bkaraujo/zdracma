//! Reads one request of HTTP/1.1 from a `std.Io.Reader`, whole: request line, fields, query and body.
//! The reader's buffer bounds the longest line; `Limits` bound the rest.
const std = @import("std");
const Allocator = std.mem.Allocator;

const http = @import("protocol/http/message/types.zig");
const wire = @import("protocol/http/wire/types.zig");
const Error = wire.ParseError;

/// The status that answers a parse failure.
pub fn statusOf(err: Error) ?http.Status {
    return switch (err) {
        error.ConnectionClosed, error.ReadFailed, error.OutOfMemory => null,
        error.BadRequest => .bad_request,
        error.MethodNotAllowed => .method_not_allowed,
        error.HeadTooLarge => .header_fields_too_large,
        error.BodyTooLarge => .payload_too_large,
    };
}

pub fn readRequest(arena: Allocator, reader: *std.Io.Reader, limits: wire.Limits) Error!http.Request {
    const lines = @import("protocol/http/wire/lines.zig");
    var budget = limits.max_head;
    const line = try lines.readLine(reader, &budget);
    var parts = std.mem.splitScalar(u8, line, ' ');
    const method_text = parts.first();
    // Copied: reading the fields may move what the reader's buffer holds.
    const target = try arena.dupe(u8, parts.next() orelse return error.BadRequest);
    const version = parts.next() orelse return error.BadRequest;
    if (parts.next() != null or !std.mem.startsWith(u8, version, "HTTP/1.")) return error.BadRequest;

    const method = http.Method.parse(method_text) orelse return error.MethodNotAllowed;

    const max_body = limits.bodyOf(method_text, target);

    var request: http.Request = .{ .method = method, .path = "" };
    try lines.readFields(arena, reader, limits, &budget, &request.headers);

    const targets = @import("protocol/http/message/target.zig");
    try targets.splitTarget(arena, target, &request);
    request.body = try lines.readBody(arena, reader, &request.headers, max_body);
    return request;
}
