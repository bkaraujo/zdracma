//! The client side of one connection of HTTP/2 (RFC 9113), by prior knowledge, with no TLS: `open` writes the preface
//! and the client's SETTINGS; `handshake` reads the server's first frame, which must be its SETTINGS (anything else, or
//! nothing, is `NotHttp2`: the server speaks HTTP/1.1); `exchange` sends one call on a new stream and reads frames until
//! its reply ends. One call at a time. What the server's windows do not take of a body waits for its WINDOW_UPDATE; the
//! receive windows go back as each DATA arrives. Any error leaves the connection unusable: the caller closes it.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const Writer = std.Io.Writer;

const client = @import("protocol/http/client/types.zig");
const Call = client.Call;
const Reply = client.Reply;
const Limits = @import("protocol/http/wire/types.zig").Limits;
const types = @import("protocol/http2/client/types.zig");
const Connection = types.Connection;
const Error = types.ClientError;
const Stream = types.ClientStream;
const Field = @import("protocol/http2/hpack/types.zig").Field;
const frame = @import("protocol/http2/wire/frame.zig");
const wire = @import("protocol/http2/wire/types.zig");
const Header = wire.Header;
const flags = wire.flags;

pub fn init(gpa: Allocator, limits: Limits) Connection {
    return .{ .limits = limits, .decoder = .init(gpa, 4096) };
}

pub fn deinit(self: *Connection) void {
    self.decoder.deinit();
}

/// The preface and the client's SETTINGS: no server push, and the largest head it takes.
pub fn open(self: *const Connection, out: *Writer) Writer.Error!void {
    try out.writeAll(wire.preface);
    try frame.writeSettings(out, &.{
        .{ .id = .enable_push, .value = 0 },
        .{ .id = .max_header_list_size, .value = @intCast(@min(self.limits.max_head, std.math.maxInt(u32))) },
    });
    try out.flush();
}

/// The server's first frame: its SETTINGS, acknowledged. Anything else, or none, is `NotHttp2`.
pub fn handshake(self: *Connection, reader: *Reader, out: *Writer) Error!void {
    const header = frame.readHeader(reader) catch return error.NotHttp2;
    const settings = header.kind == .settings and header.stream == 0 and !header.has(flags.ack);
    if (!settings or header.length > wire.min_frame_size or header.length % 6 != 0) return error.NotHttp2;
    const payload = self.payload[0..header.length];
    reader.readSliceAll(payload) catch return error.NotHttp2;
    try self.peer.apply(payload);
    try frame.write(out, .settings, flags.ack, 0, "");
    try out.flush();
}

/// Sends `call` on a new stream and reads frames until its reply ends; the reply lives in `arena`.
// parameters: 6
// unwraps: 1
pub fn exchange(self: *Connection, arena: Allocator, reader: *Reader, out: *Writer, authority: []const u8, call: Call) Error!Reply {
    if (self.gone) return error.PeerLeft;
    if (self.next_stream > std.math.maxInt(u31) - 2) return error.Exhausted;
    var stream: Stream = .{ .id = self.next_stream, .window = self.peer.initial_window_size };
    self.next_stream += 2;
    try writeHeaders(self, arena, out, stream.id, authority, call);
    var rest = call.body;
    while (rest.len > 0 and !stream.done) {
        const room = @min(self.window, stream.window, self.peer.max_frame_size);
        if (room <= 0) {
            try out.flush();
            try step(self, arena, reader, out, &stream);
            continue;
        }
        const length = @min(@as(usize, @intCast(room)), rest.len);
        const last = length == rest.len;
        try frame.write(out, .data, if (last) flags.end_stream else 0, stream.id, rest[0..length]);
        self.window -= @intCast(length);
        stream.window -= @intCast(length);
        rest = rest[length..];
    }
    try out.flush();
    while (!stream.done) try step(self, arena, reader, out, &stream);
    // A stream is done only after the reply's fields.
    var reply = stream.reply orelse unreachable;
    reply.body = stream.body.items;
    return reply;
}

/// The fields of `call` in a HEADERS frame and as many CONTINUATION frames as the server's frame size asks.
// parameters: 6
fn writeHeaders(self: *Connection, arena: Allocator, out: *Writer, id: u31, authority: []const u8, call: Call) Error!void {
    const list = try fieldsOf(arena, authority, call);
    var rest = try self.encoder.block(arena, list, self.peer.table_shrunk);
    var kind: wire.FrameType = .headers;
    var first_flags: u8 = if (call.body.len == 0) flags.end_stream else 0;
    while (true) {
        const length = @min(rest.len, self.peer.max_frame_size);
        const last = length == rest.len;
        try frame.write(out, kind, first_flags | (if (last) flags.end_headers else 0), id, rest[0..length]);
        if (last) return;
        rest = rest[length..];
        kind = .continuation;
        first_flags = 0;
    }
}

/// Reads one frame and acts on it.
fn step(self: *Connection, arena: Allocator, reader: *Reader, out: *Writer, stream: *Stream) Error!void {
    const header = try frame.readHeader(reader);
    if (header.length > wire.min_frame_size) return error.FrameSizeError;
    const payload = self.payload[0..header.length];
    try reader.readSliceAll(payload);
    if (stream.continuing and (header.kind != .continuation or header.stream != stream.id)) return error.ProtocolError;
    switch (header.kind) {
        .data => try onData(self, arena, out, header, payload, stream),
        .headers => try onHeaders(self, arena, header, payload, stream),
        .continuation => try onContinuation(self, arena, header, payload, stream),
        .settings => try onSettings(self, out, header, payload, stream),
        .ping => try onPing(out, header, payload),
        .window_update => try onWindowUpdate(self, header, payload, stream),
        .rst_stream => try onReset(header, payload, stream),
        .goaway => try onGoaway(self, header, payload, stream),
        .push_promise => return error.ProtocolError,
        .priority, _ => {},
    }
    try out.flush();
}

// parameters: 6
fn onData(self: *Connection, arena: Allocator, out: *Writer, header: Header, payload: []const u8, stream: *Stream) Error!void {
    if (header.stream == 0) return error.ProtocolError;
    // The connection's window comes back whatever becomes of the bytes.
    if (header.length > 0) try frame.writeWindowUpdate(out, 0, header.length);
    // A stream of a call already answered.
    if (header.stream != stream.id) return;
    if (stream.reply == null) return error.ProtocolError;
    const data = try frame.unpad(header, payload);
    if (stream.body.items.len + data.len > self.limits.max_body) return error.BodyTooLarge;
    try stream.body.appendSlice(arena, data);
    if (header.has(flags.end_stream)) {
        stream.done = true;
    } else if (header.length > 0) {
        try frame.writeWindowUpdate(out, stream.id, header.length);
    }
}

fn onHeaders(self: *Connection, arena: Allocator, header: Header, payload: []const u8, stream: *Stream) Error!void {
    if (header.stream != stream.id) return error.ProtocolError;
    var fragment = try frame.unpad(header, payload);
    if (header.has(flags.priority)) {
        if (fragment.len < 5) return error.FrameSizeError;
        fragment = fragment[5..];
    }
    // After the reply's fields, only trailers, which end the stream.
    if (stream.reply != null and !header.has(flags.end_stream)) return error.ProtocolError;
    stream.block.clearRetainingCapacity();
    stream.ending = header.has(flags.end_stream);
    try collect(self, arena, stream, fragment);
    if (header.has(flags.end_headers)) return headersDone(self, arena, stream);
    stream.continuing = true;
}

fn onContinuation(self: *Connection, arena: Allocator, header: Header, payload: []const u8, stream: *Stream) Error!void {
    if (!stream.continuing) return error.ProtocolError;
    try collect(self, arena, stream, payload);
    if (header.has(flags.end_headers)) try headersDone(self, arena, stream);
}

/// Adds a piece of a header block; a block far beyond the limit of the head ends the connection.
fn collect(self: *const Connection, arena: Allocator, stream: *Stream, fragment: []const u8) Error!void {
    if (stream.block.items.len + fragment.len > 2 * self.limits.max_head) return error.HeadTooLarge;
    try stream.block.appendSlice(arena, fragment);
}

/// The reply's fields; an informational reply (1xx) is skipped, trailers are dropped.
fn headersDone(self: *Connection, arena: Allocator, stream: *Stream) Error!void {
    stream.continuing = false;
    const decoded = self.decoder.decode(arena, stream.block.items, 2 * self.limits.max_head) catch |err| return switch (err) {
        error.CompressionFailed => error.CompressionError,
        error.TooLarge => error.HeadTooLarge,
        error.OutOfMemory => error.OutOfMemory,
    };
    if (stream.reply == null) {
        const reply = try replyOf(arena, decoded, self.limits);
        if (reply.status.code() < 200) {
            if (stream.ending) return error.ProtocolError;
            return;
        }
        stream.reply = reply;
    }
    if (stream.ending) stream.done = true;
}

fn onSettings(self: *Connection, out: *Writer, header: Header, payload: []const u8, stream: *Stream) Error!void {
    if (header.stream != 0) return error.ProtocolError;
    if (header.has(flags.ack)) {
        if (payload.len != 0) return error.FrameSizeError;
        return;
    }
    const before: i64 = self.peer.initial_window_size;
    try self.peer.apply(payload);
    stream.window += @as(i64, self.peer.initial_window_size) - before;
    if (stream.window > wire.max_window) return error.FlowControlError;
    try frame.write(out, .settings, flags.ack, 0, "");
}

fn onWindowUpdate(self: *Connection, header: Header, payload: []const u8, stream: *Stream) Error!void {
    if (payload.len != 4) return error.FrameSizeError;
    const increment = std.mem.readInt(u32, payload[0..4], .big) & 0x7fff_ffff;
    if (increment == 0) return error.ProtocolError;
    const window = if (header.stream == 0) &self.window else if (header.stream == stream.id) &stream.window else return;
    window.* += @as(i64, increment);
    if (window.* > wire.max_window) return error.FlowControlError;
}

/// GOAWAY: a call the server took ends as usual; one it did not is `PeerLeft`.
fn onGoaway(self: *Connection, header: Header, payload: []const u8, stream: *const Stream) Error!void {
    if (header.stream != 0) return error.ProtocolError;
    if (payload.len < 8) return error.FrameSizeError;
    self.gone = true;
    const last = std.mem.readInt(u32, payload[0..4], .big) & 0x7fff_ffff;
    if (last < stream.id) return error.PeerLeft;
}

fn onPing(out: *Writer, header: Header, payload: []const u8) Error!void {
    if (header.stream != 0) return error.ProtocolError;
    if (payload.len != 8) return error.FrameSizeError;
    if (header.has(flags.ack)) return;
    try frame.write(out, .ping, flags.ack, 0, payload);
}

fn onReset(header: Header, payload: []const u8, stream: *const Stream) Error!void {
    if (header.stream == 0) return error.ProtocolError;
    if (payload.len != 4) return error.FrameSizeError;
    if (header.stream == stream.id) return error.StreamReset;
}

/// The fields of a call: the pseudo-fields first, then the caller's in lower case, and `content-length` when sized.
fn fieldsOf(arena: Allocator, authority: []const u8, call: Call) Error![]const Field {
    if (call.path.len == 0 or call.path[0] != '/' or std.mem.findAny(u8, call.path, " \t\r\n\x00") != null) return error.InvalidCall;

    const headers_mod = @import("protocol/http/message/headers.zig");
    if (!headers_mod.valid("host", authority)) return error.InvalidCall;
    var list: std.ArrayList(Field) = .empty;

    const calls = @import("protocol/http/client/call.zig");
    try list.appendSlice(arena, &.{
        .{ .name = ":method", .value = calls.methodName(call.method) },
        .{ .name = ":scheme", .value = "http" },
        .{ .name = ":authority", .value = authority },
        .{ .name = ":path", .value = call.path },
    });
    for (call.headers) |field| {
        if (!headers_mod.valid(field.name, field.value)) return error.InvalidCall;
        if (calls.reserved(field.name)) continue;
        try list.append(arena, .{ .name = try std.ascii.allocLowerString(arena, field.name), .value = field.value });
    }
    if (call.sized()) try list.append(arena, .{ .name = "content-length", .value = try std.fmt.allocPrint(arena, "{d}", .{call.body.len}) });
    return list.items;
}

/// The reply that `fields` start: `:status` first, then regular fields in lower case.
fn replyOf(arena: Allocator, fields: []const Field, limits: Limits) Error!Reply {
    if (fields.len > limits.max_fields + 1) return error.HeadTooLarge;
    if (fields.len == 0 or !std.mem.eql(u8, fields[0].name, ":status")) return error.ProtocolError;
    const status_text = fields[0].value;
    if (status_text.len != 3) return error.ProtocolError;
    const number = std.fmt.parseInt(u16, status_text, 10) catch return error.ProtocolError;

    const http = @import("protocol/http/message/types.zig");
    var reply: Reply = .{ .status = http.Status.custom(number) orelse return error.ProtocolError };
    var size: usize = 0;

    const hpack = @import("protocol/http2/hpack/hpack.zig");
    for (fields[1..]) |field| {
        size += hpack.entrySize(field);
        if (field.name.len == 0 or field.name[0] == ':') return error.ProtocolError;
        for (field.name) |char| {
            if (std.ascii.isUpper(char)) return error.ProtocolError;
        }
        reply.headers.add(arena, field.name, field.value) catch |err| return switch (err) {
            error.InvalidHeader => error.ProtocolError,
            error.OutOfMemory => error.OutOfMemory,
        };
    }
    if (size > limits.max_head) return error.HeadTooLarge;
    return reply;
}
