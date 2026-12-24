//! Reads one request from a `std.Io.Reader`: request line, fields, query and body (fixed length or chunked).
//! The reader's buffer bounds the longest line; `Limits` bound the rest.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;

const headers_mod = @import("protocol/http/headers.zig");
const message = @import("protocol/http/message.zig");
const status_mod = @import("protocol/http/status.zig");

pub const Limits = struct {
    /// Request line plus fields, in bytes.
    max_head: usize = 16 * 1024,
    max_fields: usize = 100,
    max_body: usize = 1024 * 1024,
    /// The limit of the body of the routes that need another than `max_body`, by the method and the path as they came
    /// (escapes not decoded); null for those that don't.
    body_of: *const fn (method: []const u8, path: []const u8) ?usize = sameBody,

    /// The limit of the body of a request to `target`, its query included.
    pub fn bodyOf(self: *const Limits, method: []const u8, target: []const u8) usize {
        const mark = std.mem.findScalar(u8, target, '?') orelse target.len;
        return self.body_of(method, target[0..mark]) orelse self.max_body;
    }
};

fn sameBody(_: []const u8, _: []const u8) ?usize {
    return null;
}

pub const Error = error{
    /// The peer closed before a full request: nothing to answer.
    ConnectionClosed,
    ReadFailed,
    BadRequest,
    MethodNotAllowed,
    HeadTooLarge,
    BodyTooLarge,
    OutOfMemory,
};

/// The status that answers a parse failure.
pub fn statusOf(err: Error) ?status_mod.Status {
    return switch (err) {
        error.ConnectionClosed, error.ReadFailed, error.OutOfMemory => null,
        error.BadRequest => .bad_request,
        error.MethodNotAllowed => .method_not_allowed,
        error.HeadTooLarge => .header_fields_too_large,
        error.BodyTooLarge => .payload_too_large,
    };
}

pub fn readRequest(arena: Allocator, reader: *Reader, limits: Limits) Error!message.Request {
    var budget = limits.max_head;
    const line = try readLine(reader, &budget);
    var parts = std.mem.splitScalar(u8, line, ' ');
    const method_text = parts.first();
    // Copied: reading the fields may move what the reader's buffer holds.
    const target = try arena.dupe(u8, parts.next() orelse return error.BadRequest);
    const version = parts.next() orelse return error.BadRequest;
    if (parts.next() != null or !std.mem.startsWith(u8, version, "HTTP/1.")) return error.BadRequest;

    const method_mod = @import("protocol/http/method.zig");
    const method = method_mod.Method.parse(method_text) orelse return error.MethodNotAllowed;

    const max_body = limits.bodyOf(method_text, target);

    var request: message.Request = .{ .method = method, .path = "" };
    try readFields(arena, reader, limits, &budget, &request.headers);
    try splitTarget(arena, target, &request);
    request.body = try readBody(arena, reader, &request.headers, max_body);
    return request;
}

/// A line without its end, in the reader's buffer: the next read may overwrite it.
pub fn readLine(reader: *Reader, budget: *usize) Error![]const u8 {
    const raw = reader.takeDelimiterInclusive('\n') catch |err| return mapRead(err);
    if (raw.len > budget.*) return error.HeadTooLarge;
    budget.* -= raw.len;
    return std.mem.trimEnd(u8, raw[0 .. raw.len - 1], "\r");
}

pub fn mapRead(err: Reader.DelimiterError) Error {
    return switch (err) {
        error.EndOfStream => error.ConnectionClosed,
        error.ReadFailed => error.ReadFailed,
        error.StreamTooLong => error.HeadTooLarge,
    };
}

pub fn mapHeader(err: headers_mod.Error) Error {
    return switch (err) {
        error.InvalidHeader => error.BadRequest,
        error.OutOfMemory => error.OutOfMemory,
    };
}

pub fn readFields(arena: Allocator, reader: *Reader, limits: Limits, budget: *usize, headers: *headers_mod.Headers) Error!void {
    while (true) {
        const line = try readLine(reader, budget);
        if (line.len == 0) return;
        if (headers.count() >= limits.max_fields) return error.HeadTooLarge;
        const colon = std.mem.findScalar(u8, line, ':') orelse return error.BadRequest;
        const value = std.mem.trim(u8, line[colon + 1 ..], " \t");
        headers.add(arena, line[0..colon], value) catch |err| return mapHeader(err);
    }
}

pub fn splitTarget(arena: Allocator, target: []const u8, request: *message.Request) Error!void {
    const mark = std.mem.findScalar(u8, target, '?') orelse target.len;
    const path = try decode(arena, target[0..mark], false);
    request.path = if (path.len > 1) std.mem.trimEnd(u8, path, "/") else path;
    if (request.path.len == 0 or request.path[0] != '/') return error.BadRequest;
    if (mark < target.len) request.query = try parseQuery(arena, target[mark + 1 ..]);
}

pub fn parseQuery(arena: Allocator, text: []const u8) Error![]const message.Param {
    var list: std.ArrayList(message.Param) = .empty;
    var pairs = std.mem.tokenizeScalar(u8, text, '&');
    while (pairs.next()) |pair| {
        const equals = std.mem.findScalar(u8, pair, '=') orelse pair.len;
        const value = if (equals < pair.len) pair[equals + 1 ..] else "";
        try list.append(arena, .{ .name = try decode(arena, pair[0..equals], true), .value = try decode(arena, value, true) });
    }
    return list.items;
}

/// Percent-decoding; `plus` also turns `+` into a space (query and forms, not paths).
pub fn decode(arena: Allocator, text: []const u8, plus: bool) Error![]const u8 {
    const out = try arena.alloc(u8, text.len);
    var length: usize = 0;
    var index: usize = 0;
    while (index < text.len) : (length += 1) {
        if (text[index] == '%') {
            out[length] = try escape(text, index);
            index += 3;
        } else {
            out[length] = if (plus and text[index] == '+') ' ' else text[index];
            index += 1;
        }
    }
    return out[0..length];
}

/// The byte of the `%XX` at `index`.
fn escape(text: []const u8, index: usize) Error!u8 {
    if (index + 3 > text.len) return error.BadRequest;
    return std.fmt.parseInt(u8, text[index + 1 .. index + 3], 16) catch error.BadRequest;
}

pub fn readBody(arena: Allocator, reader: *Reader, headers: *const headers_mod.Headers, max: usize) Error![]const u8 {
    const encoding = headers.get("transfer-encoding");
    const length = headers.get("content-length");
    if (encoding != null and length != null) return error.BadRequest;
    if (encoding) |value| {
        if (!std.ascii.eqlIgnoreCase(std.mem.trim(u8, value, " \t"), "chunked")) return error.BadRequest;
        return readChunked(arena, reader, max);
    }
    const size = std.fmt.parseInt(usize, length orelse return "", 10) catch return error.BadRequest;
    if (size > max) return error.BodyTooLarge;
    var body: std.ArrayList(u8) = .empty;
    try readInto(arena, reader, &body, size);
    return body.items;
}

/// What a body takes before any byte of it arrives.
const first_piece = 64 * 1024;

/// Reads `size` bytes more of the body. Memory follows what arrived, not what the client says it will send: each piece
/// is at most as long as all that came before it.
fn readInto(arena: Allocator, reader: *Reader, body: *std.ArrayList(u8), size: usize) Error!void {
    var left = size;
    while (left > 0) {
        const piece = @min(left, @max(first_piece, body.items.len));
        reader.readSliceAll(try body.addManyAsSlice(arena, piece)) catch |err| return mapBody(err);
        left -= piece;
    }
}

pub fn mapBody(err: Reader.Error) Error {
    return switch (err) {
        error.EndOfStream => error.BadRequest,
        error.ReadFailed => error.ReadFailed,
    };
}

fn readChunked(arena: Allocator, reader: *Reader, max: usize) Error![]const u8 {
    var body: std.ArrayList(u8) = .empty;
    var budget: usize = std.math.maxInt(usize);
    while (true) {
        const line = try readLine(reader, &budget);
        const semicolon = std.mem.findScalar(u8, line, ';') orelse line.len;
        const size = std.fmt.parseInt(usize, std.mem.trim(u8, line[0..semicolon], " \t"), 16) catch return error.BadRequest;
        if (size == 0) break;
        if (size > max - body.items.len) return error.BodyTooLarge;
        try readInto(arena, reader, &body, size);
        if ((try readLine(reader, &budget)).len != 0) return error.BadRequest;
    }
    while ((try readLine(reader, &budget)).len != 0) {}
    return body.items;
}
