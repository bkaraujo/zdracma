//! The server side of one connection of HTTP/2 (RFC 9113), from just after the client's preface: one frame read at a time
//! from a `std.Io.Reader`, the answers written to a `std.Io.Writer`. The streams arrive multiplexed; each request is
//! answered as soon as it is whole, on the thread that read its last frame, in its own arena, which lives until the
//! last byte of its answer is written. What the client's flow-control windows do not take yet waits in its stream until a
//! WINDOW_UPDATE. Bodies are whole in memory both ways: a streamed response (`Response.stream`) is gathered first.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Reader = std.Io.Reader;
const Writer = std.Io.Writer;

const logger = @import("logger.zig");
const http = @import("protocol/http/message/types.zig");
const Field = @import("protocol/http2/hpack/types.zig").Field;
const translate = @import("protocol/http2/server/fields.zig");
const types = @import("protocol/http2/server/types.zig");
const Error = types.SessionError;
const Session = types.Session;
const Stream = types.ServerStream;
const frame = @import("protocol/http2/wire/frame.zig");
const wire = @import("protocol/http2/wire/types.zig");
const Header = wire.Header;
const flags = wire.flags;

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.protocol.http2.server";

/// `max_idle_frames` counts again after this long, so the PINGs of a connection open for days never add up to a flood.
const idle_window_ms = 10_000;

pub fn init(gpa: Allocator, config: types.SessionConfig, respond: types.Respond) Session {
    logger.trace(module_name, "session opening", .{});
    return .{ .gpa = gpa, .config = config, .respond = respond, .decoder = .init(gpa, config.header_table_size) };
}

pub fn deinit(self: *Session) void {
    logger.trace(module_name, "session closing ({d} streams)", .{self.streams.items.len});
    for (self.streams.items) |stream| destroy(self, stream);
    self.streams.deinit(self.gpa);
    self.decoder.deinit();
}

/// The server's SETTINGS, the first frame after the client's preface.
pub fn open(self: *Session, out: *Writer) Writer.Error!void {
    try frame.writeSettings(out, &.{
        .{ .id = .header_table_size, .value = self.config.header_table_size },
        .{ .id = .enable_push, .value = 0 },
        .{ .id = .max_concurrent_streams, .value = self.config.max_concurrent_streams },
        .{ .id = .max_header_list_size, .value = @intCast(@min(self.config.limits.max_head, std.math.maxInt(u32))) },
    });
    try out.flush();
}

/// Reads one frame and acts on it; false when the connection must close: the client left, or broke the protocol
/// and was told so with GOAWAY.
pub fn step(self: *Session, reader: *Reader, out: *Writer) bool {
    next(self, reader, out) catch |err| return fail(self, out, err);
    out.flush() catch return false;
    return true;
}

/// Tells the client the connection ends (GOAWAY, no error): the server stops, or the connection was idle too long.
pub fn goAway(self: *Session, out: *Writer) void {
    frame.writeGoaway(out, self.last_stream, .no_error) catch return;
    out.flush() catch {};
}

fn fail(self: *Session, out: *Writer, err: Error) bool {
    const code: wire.ErrorCode = switch (err) {
        error.ReadFailed, error.EndOfStream, error.WriteFailed => return false,
        error.PeerLeft => .no_error,
        error.OutOfMemory => .internal_error,
        error.ProtocolError,
        error.FlowControlError,
        error.FrameSizeError,
        error.CompressionError,
        error.StreamClosed,
        error.EnhanceYourCalm,
        => |violation| frame.codeOf(violation),
    };
    if (code != .no_error) logger.debug(module_name, "connection error: {t}", .{code});
    frame.writeGoaway(out, self.last_stream, code) catch return false;
    out.flush() catch {};
    return false;
}

fn next(self: *Session, reader: *Reader, out: *Writer) Error!void {
    const header = try frame.readHeader(reader);
    if (header.length > wire.min_frame_size) return error.FrameSizeError;
    const payload = self.payload[0..header.length];
    try reader.readSliceAll(payload);
    if (self.continuing) |stream| {
        if (header.kind != .continuation or header.stream != stream.id) return error.ProtocolError;
    }
    try expire(self, out);
    try countIdle(self);
    switch (header.kind) {
        .data => try onData(self, out, header, payload),
        .headers => try onHeaders(self, out, header, payload),
        .priority => try onPriority(self, out, header, payload),
        .rst_stream => try onReset(self, header, payload),
        .settings => try onSettings(self, out, header, payload),
        .push_promise => return error.ProtocolError,
        .ping => try onPing(out, header, payload),
        .goaway => return if (header.stream == 0) error.PeerLeft else error.ProtocolError,
        .window_update => try onWindowUpdate(self, out, header, payload),
        .continuation => try onContinuation(self, out, header, payload),
        _ => {},
    }
}

/// Resets the streams whose request takes too long to arrive, or whose answer to be accepted. One in the middle of
/// its header block ends the connection, since the other streams wait for it.
fn expire(self: *Session, out: *Writer) Error!void {
    var index: usize = 0;
    while (index < self.streams.items.len) {
        const stream = self.streams.items[index];
        const answering = stream.state == .answering;
        const late = if (answering) stream.drain.late() else !stream.ended and stream.pace.late();
        if (!late) {
            index += 1;
            continue;
        }
        // The one in the middle of its header block cannot be forgotten: the block goes on.
        if (self.continuing) |busy_with| {
            if (!answering or busy_with == stream) return error.EnhanceYourCalm;
        }
        logger.debug(module_name, "a stream took too long ({t})", .{stream.state});
        try reset(self, out, stream, .cancel);
    }
}

/// Counts a frame as one that carries nothing, until `busy` says otherwise.
fn countIdle(self: *Session) error{EnhanceYourCalm}!void {
    const time = @import("time.zig");
    const now = time.clock.millis();
    if (now - self.idle_since_ms > idle_window_ms) {
        self.idle_since_ms = now;
        self.idle_frames = 0;
    }
    if (self.idle_frames >= self.config.max_idle_frames) return error.EnhanceYourCalm;
    self.idle_frames += 1;
}

/// The connection does what it is for: a request or an answer goes on.
fn busy(self: *Session) void {
    self.idle_frames = 0;
}

fn onHeaders(self: *Session, out: *Writer, header: Header, payload: []const u8) Error!void {
    if (header.stream == 0) return error.ProtocolError;
    var fragment = try frame.unpad(header, payload);
    if (header.has(flags.priority)) {
        if (fragment.len < 5) return error.FrameSizeError;
        fragment = fragment[5..];
    }
    const stream = if (find(self, header.stream)) |found| trailers: {
        // They may come after the answer too, one the client did not wait for.
        if (found.ended or !header.has(flags.end_stream)) return error.ProtocolError;
        break :trailers found;
    } else try begin(self, header.stream, header.has(flags.end_stream) and wasCut(self, header.stream));
    stream.block = .empty;
    if (header.has(flags.end_stream)) stream.ended = true;
    try collect(self, stream, fragment);
    if (header.has(flags.end_headers)) return headersDone(self, out, stream);
    self.continuing = stream;
}

fn onContinuation(self: *Session, out: *Writer, header: Header, payload: []const u8) Error!void {
    const stream = self.continuing orelse return error.ProtocolError;
    try collect(self, stream, payload);
    if (header.has(flags.end_headers)) try headersDone(self, out, stream);
}

/// Whether the stream was reset before the client ended it: forgotten here, since its trailers come once.
fn wasCut(self: *Session, id: u31) bool {
    const index = std.mem.findScalar(u31, &self.cut, id) orelse return false;
    self.cut[index] = 0;
    return true;
}

/// A stream the client opens: an odd number above the last one; or one reset before (`gone`), for its trailers.
fn begin(self: *Session, id: u31, gone: bool) Error!*Stream {
    if (id % 2 == 0) return error.ProtocolError;
    if (id <= self.last_stream and !gone) return error.StreamClosed;
    self.last_stream = @max(self.last_stream, id);
    const stream = try self.gpa.create(Stream);
    stream.* = .{
        .id = id,
        .gone = gone,
        .arena = .init(self.gpa),
        .window = self.peer.initial_window_size,
        .pace = .start(self.config.arrival_ms),
        .refused = self.streams.items.len >= self.config.max_concurrent_streams or full(self, 1),
    };
    self.streams.append(self.gpa, stream) catch |err| {
        stream.arena.deinit();
        self.gpa.destroy(stream);
        return err;
    };
    return stream;
}

/// Adds a piece of a header block; a block far beyond the limit of the fields ends the connection.
fn collect(self: *Session, stream: *Stream, fragment: []const u8) Error!void {
    if (stream.block.items.len + fragment.len > 2 * self.config.limits.max_head) return error.EnhanceYourCalm;
    try stream.block.appendSlice(stream.arena.allocator(), fragment);
}

fn headersDone(self: *Session, out: *Writer, stream: *Stream) Error!void {
    self.continuing = null;
    const arena = stream.arena.allocator();
    // Above `max_head` the request is a 431; far beyond it, as in `collect`, the connection ends.
    const decoded = self.decoder.decode(arena, stream.block.items, 2 * self.config.limits.max_head) catch |err| return switch (err) {
        error.CompressionFailed => error.CompressionError,
        error.TooLarge => error.EnhanceYourCalm,
        error.OutOfMemory => error.OutOfMemory,
    };
    if (stream.gone) return close(self, stream);
    if (stream.refused) return reset(self, out, stream, .refused_stream);
    // Trailers: read and dropped.
    if (stream.state == .headers) {
        stream.fields = decoded;
        stream.max_body = self.config.limits.bodyOf(fieldOf(decoded, ":method"), fieldOf(decoded, ":path"));
        stream.state = .body;
    }
    count(self, stream);
    if (stream.ended and stream.state == .body) try answer(self, out, stream);
}

fn onData(self: *Session, out: *Writer, header: Header, payload: []const u8) Error!void {
    if (header.stream == 0) return error.ProtocolError;
    // The connection's window comes back whatever becomes of the bytes.
    if (header.length > 0) try frame.writeWindowUpdate(out, 0, header.length);
    const data = try frame.unpad(header, payload);
    const stream = find(self, header.stream) orelse {
        if (header.stream > self.last_stream) return error.ProtocolError;
        return;
    };
    // Answering: the client ended its side, and the answer waits for a window.
    if (stream.state != .body) return reset(self, out, stream, .stream_closed);
    if (header.has(flags.end_stream)) stream.ended = true;
    if (stream.body.items.len + data.len > stream.max_body) {
        return send(self, out, stream, &http.Response.init(.payload_too_large, ""), false);
    }
    if (full(self, data.len)) {
        logger.debug(module_name, "streams holding {d} bytes, a body refused", .{self.held});
        return send(self, out, stream, &http.Response.init(.service_unavailable, ""), false);
    }
    if (data.len > 0) busy(self);
    stream.pace.received += data.len;
    try stream.body.appendSlice(self.gpa, data);
    count(self, stream);
    if (stream.ended) return answer(self, out, stream);
    if (header.length > 0) try frame.writeWindowUpdate(out, stream.id, header.length);
}

/// Runs the request through `respond` and starts writing the answer.
fn answer(self: *Session, out: *Writer, stream: *Stream) Error!void {
    busy(self);
    const arena = stream.arena.allocator();
    var request = translate.request(arena, stream.fields, stream.body.items, self.config.limits) catch |err| {
        const status: http.Status = switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Malformed => return reset(self, out, stream, .protocol_error),
            error.MethodNotAllowed => .method_not_allowed,
            error.HeadTooLarge => .header_fields_too_large,
            error.BadRequest => .bad_request,
        };
        return send(self, out, stream, &http.Response.init(status, ""), false);
    };
    const response = self.respond.call(self.respond.context, arena, &request);
    try send(self, out, stream, &response, request.method.headOnly());
}

/// Writes the fields of `response` and as much of its body as the windows take.
fn send(self: *Session, out: *Writer, stream: *Stream, response: *const http.Response, head_only: bool) Error!void {
    stream.state = .answering;
    stream.drain = .start(self.config.drain_ms);
    const arena = stream.arena.allocator();
    var answered = response.*;
    const body = gather(arena, &answered) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.Failed => failed: {
            answered = http.Response.init(.internal_server_error, "");
            break :failed "";
        },
    };
    const list = try translate.ofResponse(arena, &answered, body.len);
    const block = try self.encoder.block(arena, list, self.peer.table_shrunk);
    stream.pending = if (head_only or !answered.status.hasBody()) "" else body;
    try writeHeaders(self, out, stream.id, block, stream.pending.len == 0);
    if (stream.pending.len > @min(self.window, stream.window)) try settle(self, stream);
    try flush(self, out, stream);
}

/// The header block in a HEADERS frame and as many CONTINUATION frames as the client's frame size asks.
fn writeHeaders(self: *Session, out: *Writer, id: u31, block: []const u8, end_stream: bool) Writer.Error!void {
    var rest = block;
    var kind: wire.FrameType = .headers;
    var first_flags: u8 = if (end_stream) flags.end_stream else 0;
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

/// Leaves in the stream only the answer it has to write, before it waits for the client: the memory of the request
/// may be many times that.
fn settle(self: *Session, stream: *Stream) Allocator.Error!void {
    var alone: std.heap.ArenaAllocator = .init(self.gpa);
    errdefer alone.deinit();
    const kept = try alone.allocator().dupe(u8, stream.pending);
    stream.arena.deinit();
    stream.body.clearAndFree(self.gpa);
    stream.arena = alone;
    stream.pending = kept;
    stream.block = .empty;
    stream.fields = &.{};
    count(self, stream);
}

/// Brings `held` to what `stream` holds now.
fn count(self: *Session, stream: *Stream) void {
    const now = stream.arena.queryCapacity() + stream.body.capacity;
    hold(self, stream.held, now);
    stream.held = now;
}

/// Takes a stream from holding `before` bytes to holding `now`.
fn hold(self: *Session, before: usize, now: usize) void {
    self.held = self.held - before + now;
    const total = self.config.total orelse return;
    if (now >= before) {
        _ = total.fetchAdd(now - before, .monotonic);
    } else {
        _ = total.fetchSub(before - now, .monotonic);
    }
}

/// Whether `more` bytes pass the memory of the connection, or of all of them.
fn full(self: *const Session, more: usize) bool {
    if (self.held + more > self.config.max_memory) return true;
    const total = self.config.total orelse return false;
    return total.load(.monotonic) + more > self.config.max_total_memory;
}

/// Writes what the windows let of the stream's answer; once all is written the stream is done, and reset if the
/// client had not ended its side.
fn flush(self: *Session, out: *Writer, stream: *Stream) Error!void {
    while (stream.pending.len > 0) {
        const room = @min(self.window, stream.window, self.peer.max_frame_size);
        if (room <= 0) return;
        const length = @min(@as(usize, @intCast(room)), stream.pending.len);
        const last = length == stream.pending.len;
        try frame.write(out, .data, if (last) flags.end_stream else 0, stream.id, stream.pending[0..length]);
        busy(self);
        self.window -= @intCast(length);
        stream.window -= @intCast(length);
        stream.pending = stream.pending[length..];
        stream.drain.received += length;
    }
    if (!stream.ended) return reset(self, out, stream, .no_error);
    close(self, stream);
}

/// Goes on with every answer the windows held, oldest stream first.
fn flushAll(self: *Session, out: *Writer) Error!void {
    var index: usize = 0;
    while (index < self.streams.items.len) {
        const stream = self.streams.items[index];
        const before = self.streams.items.len;
        if (stream.state == .answering) try flush(self, out, stream);
        if (self.streams.items.len == before) index += 1;
    }
}

fn onPriority(self: *Session, out: *Writer, header: Header, payload: []const u8) Error!void {
    if (header.stream == 0) return error.ProtocolError;
    if (payload.len == 5) return;
    if (find(self, header.stream)) |stream| return reset(self, out, stream, .frame_size_error);
    try frame.writeReset(out, header.stream, .frame_size_error);
}

fn onReset(self: *Session, header: Header, payload: []const u8) Error!void {
    if (header.stream == 0) return error.ProtocolError;
    if (payload.len != 4) return error.FrameSizeError;
    if (find(self, header.stream)) |stream| return close(self, stream);
    if (header.stream > self.last_stream) return error.ProtocolError;
}

fn onSettings(self: *Session, out: *Writer, header: Header, payload: []const u8) Error!void {
    if (header.stream != 0) return error.ProtocolError;
    if (header.has(flags.ack)) {
        if (payload.len != 0) return error.FrameSizeError;
        return;
    }
    const before: i64 = self.peer.initial_window_size;
    try self.peer.apply(payload);
    const delta = @as(i64, self.peer.initial_window_size) - before;
    for (self.streams.items) |stream| {
        stream.window += delta;
        if (stream.window > wire.max_window) return error.FlowControlError;
    }
    try frame.write(out, .settings, flags.ack, 0, "");
    if (delta > 0) try flushAll(self, out);
}

fn onWindowUpdate(self: *Session, out: *Writer, header: Header, payload: []const u8) Error!void {
    if (payload.len != 4) return error.FrameSizeError;
    const increment = std.mem.readInt(u32, payload[0..4], .big) & 0x7fff_ffff;
    if (header.stream == 0) {
        if (increment == 0) return error.ProtocolError;
        self.window += @as(i64, increment);
        if (self.window > wire.max_window) return error.FlowControlError;
        return flushAll(self, out);
    }
    const stream = find(self, header.stream) orelse {
        if (header.stream > self.last_stream) return error.ProtocolError;
        return;
    };
    if (increment == 0) return reset(self, out, stream, .protocol_error);
    stream.window += @as(i64, increment);
    if (stream.window > wire.max_window) return reset(self, out, stream, .flow_control_error);
    if (stream.state == .answering) try flush(self, out, stream);
}

fn find(self: *const Session, id: u31) ?*Stream {
    for (self.streams.items) |stream| {
        if (stream.id == id) return stream;
    }
    return null;
}

/// Resets the stream with `code` and forgets it.
fn reset(self: *Session, out: *Writer, stream: *Stream, code: wire.ErrorCode) Writer.Error!void {
    try frame.writeReset(out, stream.id, code);
    if (!stream.ended) {
        self.cut[self.cut_next] = stream.id;
        self.cut_next = (self.cut_next + 1) % types.cut_streams;
    }
    close(self, stream);
}

fn close(self: *Session, stream: *Stream) void {
    for (self.streams.items, 0..) |candidate, index| {
        if (candidate == stream) {
            _ = self.streams.orderedRemove(index);
            break;
        }
    }
    destroy(self, stream);
}

fn destroy(self: *Session, stream: *Stream) void {
    hold(self, stream.held, 0);
    stream.body.deinit(self.gpa);
    stream.arena.deinit();
    self.gpa.destroy(stream);
}

/// The value of field `name`; empty without it, which `translate.request` refuses.
fn fieldOf(fields: []const Field, name: []const u8) []const u8 {
    for (fields) |field| {
        if (std.mem.eql(u8, field.name, name)) return field.value;
    }
    return "";
}

fn onPing(out: *Writer, header: Header, payload: []const u8) Error!void {
    if (header.stream != 0) return error.ProtocolError;
    if (payload.len != 8) return error.FrameSizeError;
    if (header.has(flags.ack)) return;
    try frame.write(out, .ping, flags.ack, 0, payload);
}

/// The whole body of `response`; a stream that fails is `Failed`.
fn gather(arena: Allocator, response: *const http.Response) error{ Failed, OutOfMemory }![]const u8 {
    switch (response.body) {
        .bytes => |bytes| return bytes,
        .stream => |streamed| {
            var out = Writer.Allocating.init(arena);
            streamed.write(streamed.context, .{ .out = &out.writer, .framed = false }) catch |err| return switch (err) {
                error.OutOfMemory, error.WriteFailed => error.OutOfMemory,
                else => error.Failed,
            };
            return out.written();
        },
    }
}
