//! The methods of `Response` and of the `Chunked` that writes a streamed one: what a handler makes of them.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("protocol/http/message/types.zig");
const Response = types.Response;

pub fn init(status: types.Status, body: []const u8) Response {
    return .{ .status = status, .body = .{ .bytes = body } };
}

pub fn noContent() Response {
    return init(.no_content, "");
}

/// A body written on the fly with chunked transfer encoding (server-sent events, for one).
pub fn stream(write: types.StreamFn, context: ?*anyopaque) Response {
    return .{ .body = .{ .stream = .{ .write = write, .context = context } } };
}

pub fn header(self: *Response, arena: Allocator, name: []const u8, value: []const u8) types.HeaderError!void {
    try self.headers.set(arena, name, value);
}

pub fn mediaType(self: *Response, arena: Allocator, media: types.MediaType) types.HeaderError!void {
    try self.headers.set(arena, "content-type", media.contentType());
}

/// Cookies accumulate: each call adds a `Set-Cookie` field.
pub fn cookie(self: *Response, arena: Allocator, value: types.Cookie) !void {
    var out = std.Io.Writer.Allocating.init(arena);
    value.render(&out.writer) catch |err| switch (err) {
        error.InvalidCookie => return error.InvalidHeader,
        error.WriteFailed => return error.OutOfMemory,
    };
    try self.headers.add(arena, "set-cookie", out.written());
}

/// One piece of a streamed body.
pub fn writeChunk(self: types.Chunked, bytes: []const u8) !void {
    if (bytes.len == 0) return;
    if (!self.framed) return self.out.writeAll(bytes);
    try self.out.print("{x}\r\n", .{bytes.len});
    try self.out.writeAll(bytes);
    try self.out.writeAll("\r\n");
    try self.out.flush();
}
