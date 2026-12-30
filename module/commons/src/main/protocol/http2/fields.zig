//! Between the header fields of HTTP/2 and the request and the response of `protocol/http` (RFC 9113, 8.2 and 8.3):
//! the pseudo-fields, the fields HTTP/2 forbids and the cookies it lets the client split.
const std = @import("std");
const Allocator = std.mem.Allocator;

const message = @import("protocol/http/message.zig");
const parser = @import("protocol/http/parser.zig");
const hpack = @import("protocol/http2/hpack.zig");

/// Why the fields of a stream make no request, and what the client gets for it.
pub const Error = error{
    /// Not a valid request of HTTP/2: the stream is reset with PROTOCOL_ERROR.
    Malformed,
    /// Answered 405, as in HTTP/1.1.
    MethodNotAllowed,
    /// More fields, or more bytes of fields, than the limits: answered 431.
    HeadTooLarge,
    /// A path that does not decode: answered 400.
    BadRequest,
    OutOfMemory,
};

/// The fields HTTP/1.1 uses for the connection, which HTTP/2 forbids (RFC 9113, 8.2.2).
const connection_specific = [_][]const u8{ "connection", "keep-alive", "proxy-connection", "transfer-encoding", "upgrade" };

pub fn connectionSpecific(name: []const u8) bool {
    for (connection_specific) |forbidden| {
        if (std.mem.eql(u8, forbidden, name)) return true;
    }
    return false;
}

/// The pseudo-fields of a request (`:method` and the others) as they arrive; null while one has not come.
const Pseudo = struct {
    method: ?[]const u8 = null,
    scheme: ?[]const u8 = null,
    path: ?[]const u8 = null,
    authority: ?[]const u8 = null,

    fn slot(self: *Pseudo, name: []const u8) ?*?[]const u8 {
        inline for (.{ "method", "scheme", "path", "authority" }) |field| {
            if (std.mem.eql(u8, name, ":" ++ field)) return &@field(self, field);
        }
        return null;
    }
};

/// The request the fields and `body` of a stream make; everything in `arena`. `:authority` becomes `host` when the
/// client sent none; the cookies come together in one field.
pub fn request(arena: Allocator, fields: []const hpack.Field, body: []const u8, limits: parser.Limits) Error!message.Request {
    if (fields.len > limits.max_fields) return error.HeadTooLarge;
    var made: message.Request = .{ .method = .get, .path = "", .body = body };
    var pseudo: Pseudo = .{};
    var cookies: std.ArrayList(u8) = .empty;
    var regular = false;
    var size: usize = 0;
    for (fields) |field| {
        size += hpack.entrySize(field);
        if (std.mem.startsWith(u8, field.name, ":")) {
            const slot = pseudo.slot(field.name) orelse return error.Malformed;
            if (regular or slot.* != null) return error.Malformed;
            slot.* = field.value;
            continue;
        }
        regular = true;
        try add(arena, &made, field, &cookies);
    }
    if (size > limits.max_head) return error.HeadTooLarge;
    const method = pseudo.method orelse return error.Malformed;
    const target = pseudo.path orelse return error.Malformed;
    if (pseudo.scheme == null) return error.Malformed;
    const methods = @import("protocol/http/method.zig");
    made.method = methods.Method.parse(method) orelse return error.MethodNotAllowed;
    parser.splitTarget(arena, target, &made) catch |err| return switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        else => error.BadRequest,
    };
    if (pseudo.authority) |authority| {
        if (made.headers.get("host") == null) try headerOf(arena, &made, "host", authority);
    }
    if (cookies.items.len > 0) try headerOf(arena, &made, "cookie", cookies.items);
    try checkLength(&made);
    return made;
}

/// A regular field: in lower case, not one of the connection's; `te` only as `trailers`.
fn add(arena: Allocator, made: *message.Request, field: hpack.Field, cookies: *std.ArrayList(u8)) Error!void {
    for (field.name) |char| {
        if (std.ascii.isUpper(char)) return error.Malformed;
    }
    if (connectionSpecific(field.name)) return error.Malformed;
    if (std.mem.eql(u8, field.name, "te") and !std.mem.eql(u8, field.value, "trailers")) return error.Malformed;
    if (std.mem.eql(u8, field.name, "cookie")) {
        if (cookies.items.len > 0) try cookies.appendSlice(arena, "; ");
        try cookies.appendSlice(arena, field.value);
        return;
    }
    try headerOf(arena, made, field.name, field.value);
}

fn headerOf(arena: Allocator, made: *message.Request, name: []const u8, value: []const u8) Error!void {
    made.headers.add(arena, name, value) catch |err| return switch (err) {
        error.InvalidHeader => error.Malformed,
        error.OutOfMemory => error.OutOfMemory,
    };
}

/// A `content-length` must say the size of the body that came.
fn checkLength(made: *const message.Request) Error!void {
    const text = (made.headers.only("content-length") catch return error.Malformed) orelse return;
    const length = parser.number(text, 10) catch return error.Malformed;
    if (length != made.body.len) return error.Malformed;
}

/// The fields of `response`: `:status` first, the fields of HTTP/1.1's connection left out, and `content-length` set to
/// `length` when the status has a body.
pub fn ofResponse(arena: Allocator, response: *const message.Response, length: usize) Allocator.Error![]const hpack.Field {
    var list: std.ArrayList(hpack.Field) = .empty;
    try list.append(arena, .{ .name = ":status", .value = try std.fmt.allocPrint(arena, "{d}", .{response.status.code()}) });
    for (response.headers.entries.items) |entry| {
        if (connectionSpecific(entry.name) or std.mem.eql(u8, entry.name, "content-length")) continue;
        try list.append(arena, .{ .name = entry.name, .value = entry.value });
    }
    if (response.status.hasBody()) {
        try list.append(arena, .{ .name = "content-length", .value = try std.fmt.allocPrint(arena, "{d}", .{length}) });
    }
    return list.items;
}
