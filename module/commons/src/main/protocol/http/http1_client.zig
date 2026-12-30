//! The client side of HTTP/1.1 on one connection: writes a `Call` to a `std.Io.Writer` and reads its `Reply` from a
//! `std.Io.Reader`. The reply's head is bounded by `Limits.max_head` and `max_fields`, its body by `max_body`.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const Writer = std.Io.Writer;

const calls = @import("protocol/http/call.zig");
const Call = calls.Call;
const Reply = calls.Reply;
const parser = @import("protocol/http/parser.zig");
const Status = @import("protocol/http/status.zig").Status;

/// Why an exchange failed. The connection is then of no more use: `client.zig` drops it.
pub const Error = error{
    /// A path or a field that would break the request line or the head.
    InvalidCall,
    WriteFailed,
    /// The server closed before a whole reply.
    ConnectionClosed,
    ReadFailed,
    /// Not a reply of HTTP/1.1.
    BadResponse,
    HeadTooLarge,
    BodyTooLarge,
    OutOfMemory,
};

/// The reply, and what becomes of the connection it came on.
pub const Answer = struct {
    reply: Reply,
    /// Whether the connection can carry the next call.
    keep: bool,
};

/// Writes `call` and reads its reply.
// parameters: 6
pub fn exchange(arena: Allocator, reader: *Reader, out: *Writer, host: []const u8, call: Call, limits: parser.Limits) Error!Answer {
    try writeCall(out, host, call);
    return readReply(arena, reader, limits, call.method.headOnly());
}

/// The request line, `host`, the caller's fields, `content-length` when the call is sized, and the body.
pub fn writeCall(out: *Writer, host: []const u8, call: Call) Error!void {
    if (call.path.len == 0 or call.path[0] != '/' or std.mem.findAny(u8, call.path, " \t\r\n\x00") != null) return error.InvalidCall;

    const headers_mod = @import("protocol/http/headers.zig");
    if (!headers_mod.valid("host", host)) return error.InvalidCall;
    for (call.headers) |field| {
        if (!headers_mod.valid(field.name, field.value)) return error.InvalidCall;
    }
    try out.print("{s} {s} HTTP/1.1\r\nhost: {s}\r\n", .{ calls.methodName(call.method), call.path, host });
    for (call.headers) |field| {
        if (!calls.reserved(field.name)) try out.print("{s}: {s}\r\n", .{ field.name, field.value });
    }
    if (call.sized()) try out.print("content-length: {d}\r\n", .{call.body.len});
    try out.writeAll("\r\n");
    try out.writeAll(call.body);
    try out.flush();
}

/// The reply to a call; informational replies (1xx) are skipped. `head_only`: the call was a HEAD, so no body follows.
pub fn readReply(arena: Allocator, reader: *Reader, limits: parser.Limits, head_only: bool) Error!Answer {
    while (true) {
        var budget = limits.max_head;
        const status = try readStatus(reader, &budget);
        var reply: Reply = .{ .status = status };
        parser.readFields(arena, reader, limits, &budget, &reply.headers) catch |err| return map(err);
        if (status.code() >= 200) return readBody(arena, reader, limits, head_only, reply);
    }
}

fn readBody(arena: Allocator, reader: *Reader, limits: parser.Limits, head_only: bool, head: Reply) Error!Answer {
    var reply = head;
    const close = if (reply.header("connection")) |value| std.ascii.eqlIgnoreCase(value, "close") else false;
    if (head_only or !reply.status.hasBody()) return .{ .reply = reply, .keep = !close };
    // Without a length or chunks the body runs until the server closes: the connection is not reused.
    const framed = reply.header("content-length") != null or reply.header("transfer-encoding") != null;
    if (!framed) {
        reply.body = reader.allocRemaining(arena, .limited(limits.max_body)) catch |err| return switch (err) {
            error.StreamTooLong => error.BodyTooLarge,
            error.ReadFailed => error.ReadFailed,
            error.OutOfMemory => error.OutOfMemory,
        };
        return .{ .reply = reply, .keep = false };
    }
    reply.body = parser.readBody(arena, reader, &reply.headers, limits.max_body) catch |err| return map(err);
    return .{ .reply = reply, .keep = !close };
}

/// The status of the status line: `HTTP/1.x`, three digits, the reason.
fn readStatus(reader: *Reader, budget: *usize) Error!Status {
    const line = parser.readLine(reader, budget) catch |err| return map(err);
    if (!std.mem.startsWith(u8, line, "HTTP/1.")) return error.BadResponse;
    var parts = std.mem.splitScalar(u8, line, ' ');
    _ = parts.first();
    const text = parts.next() orelse return error.BadResponse;
    if (text.len != 3) return error.BadResponse;
    const number = std.fmt.parseInt(u16, text, 10) catch return error.BadResponse;
    return Status.custom(number) orelse error.BadResponse;
}

fn map(err: parser.Error) Error {
    return switch (err) {
        error.ConnectionClosed => error.ConnectionClosed,
        error.ReadFailed => error.ReadFailed,
        error.BadRequest, error.MethodNotAllowed => error.BadResponse,
        error.HeadTooLarge => error.HeadTooLarge,
        error.BodyTooLarge => error.BodyTooLarge,
        error.OutOfMemory => error.OutOfMemory,
    };
}
