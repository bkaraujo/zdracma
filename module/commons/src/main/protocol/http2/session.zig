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
const message = @import("protocol/http/message.zig");
const Pace = @import("protocol/http/pace.zig").Pace;
const parser = @import("protocol/http/parser.zig");
const translate = @import("protocol/http2/fields.zig");
const frame = @import("protocol/http2/frame.zig");
const hpack = @import("protocol/http2/hpack.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.protocol.http2";

/// Answers one request; the response lives in `arena`.
pub const Respond = struct {
    context: ?*anyopaque = null,
    call: *const fn (context: ?*anyopaque, arena: Allocator, request: *message.Request) message.Response,
};

/// The limits of one connection; the HTTP server fills it from its own.
pub const Config = struct {
    limits: parser.Limits = .{},
    /// Streams open at once; a client that opens more has the new ones refused (REFUSED_STREAM).
    max_concurrent_streams: u32 = 100,
    /// The size of the HPACK table the client's encoder may fill.
    header_table_size: u32 = 4096,
    /// Bytes the streams of the connection may hold together: the bodies still arriving and the answers the client does
    /// not take yet. Past it a body is answered 503 and a new stream refused, whoever opened the others.
    max_memory: usize = 64 * 1024 * 1024,
    /// Held by the streams of every connection that shares it, and the most they may hold together: many
    /// connections within `max_memory` each would otherwise add up without a limit. Null counts this one only.
    total: ?*std.atomic.Value(usize) = null,
    max_total_memory: usize = 256 * 1024 * 1024,
    /// How long a request may take to arrive as a whole (`Pace.grace_ms`); past it its stream is reset. 0 is no limit.
    arrival_ms: u32 = 0,
    /// How long the client may take to accept an answer that its windows hold, as `arrival_ms` with a request: the
    /// grace, and more as the answer goes; past it the stream is reset. 0 is no limit.
    drain_ms: u32 = 0,
    /// Frames in a row, within `idle_window_ms`, that ask for work and carry nothing (PING, SETTINGS, RST_STREAM, empty
    /// DATA...); past them the client is flooding, and the connection ends with ENHANCE_YOUR_CALM.
    max_idle_frames: u32 = 1000,
};

/// Streams reset before the client ended them that the session remembers: the trailers of one may still be on their way.
const cut_streams = 128;

/// `max_idle_frames` counts again after this long, so the PINGs of a connection open for days never add up to a flood.
const idle_window_ms = 10_000;

/// One request and its answer, from the first HEADERS to the last byte sent. The session allocates and frees it.
const Stream = struct {
    id: u31,
    arena: std.heap.ArenaAllocator,
    state: enum { headers, body, answering } = .headers,
    /// Beyond `max_concurrent_streams`: its block is decoded, to keep HPACK in step, and the stream reset.
    refused: bool = false,
    /// Reset before: only its trailers are read, to keep HPACK in step.
    gone: bool = false,
    /// The client ended its side (END_STREAM).
    ended: bool = false,
    /// Of its request, until `ended`.
    pace: Pace,
    /// Of its answer, once there is one: what the client has accepted of it.
    drain: Pace = .{},
    /// The most its body may have (`Limits.bodyOf`).
    max_body: usize = 0,
    block: std.ArrayList(u8) = .empty,
    fields: []const hpack.Field = &.{},
    /// Grows in the `gpa`: the arena would keep every size it had.
    body: std.ArrayList(u8) = .empty,
    /// What `Session.held` counts of it.
    held: usize = 0,
    /// What the client lets this side send on the stream; negative when SETTINGS shrank it.
    window: i64,
    /// The part of the answer's body not written yet.
    pending: []const u8 = "",
};

/// What ends the connection. `PeerLeft`: the client is leaving, which is answered with a GOAWAY of no error.
pub const Error = frame.ConnectionError || Reader.Error || Writer.Error || Allocator.Error || error{PeerLeft};

/// The state of one connection and its open streams. The reader and the writer are the caller's, given to each step.
pub const Session = struct {
    gpa: Allocator,
    config: Config,
    respond: Respond,
    decoder: hpack.Decoder,
    encoder: hpack.Encoder = .{},
    /// The settings of the client.
    peer: frame.Settings = .{},
    streams: std.ArrayList(*Stream) = .empty,
    /// Bytes the streams hold, for `Config.max_memory`.
    held: usize = 0,
    /// The last streams reset before the client ended them, 0 where there is none, and where the next one goes.
    cut: [cut_streams]u31 = @splat(0),
    cut_next: usize = 0,
    /// The highest stream the client opened.
    last_stream: u31 = 0,
    /// What the client lets this side send on the connection.
    window: i64 = frame.default_window,
    /// The stream whose header block goes on in CONTINUATION frames.
    continuing: ?*Stream = null,
    /// The frames that carried nothing since the last one that did, and when they began to be counted.
    idle_frames: u32 = 0,
    idle_since_ms: i64 = 0,
    payload: [frame.min_frame_size]u8 = undefined,

    pub fn init(gpa: Allocator, config: Config, respond: Respond) Session {
        logger.trace(module_name, "session opening", .{});
        return .{ .gpa = gpa, .config = config, .respond = respond, .decoder = .init(gpa, config.header_table_size) };
    }

    pub fn deinit(self: *Session) void {
        logger.trace(module_name, "session closing ({d} streams)", .{self.streams.items.len});
        for (self.streams.items) |stream| self.destroy(stream);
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
        self.next(reader, out) catch |err| return self.fail(out, err);
        out.flush() catch return false;
        return true;
    }

    /// Tells the client the connection ends (GOAWAY, no error): the server stops, or the connection was idle too long.
    pub fn goAway(self: *Session, out: *Writer) void {
        frame.writeGoaway(out, self.last_stream, .no_error) catch return;
        out.flush() catch {};
    }

    fn fail(self: *Session, out: *Writer, err: Error) bool {
        const code: frame.ErrorCode = switch (err) {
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
        if (header.length > frame.min_frame_size) return error.FrameSizeError;
        const payload = self.payload[0..header.length];
        try reader.readSliceAll(payload);
        if (self.continuing) |stream| {
            if (header.kind != .continuation or header.stream != stream.id) return error.ProtocolError;
        }
        try self.expire(out);
        try self.countIdle();
        switch (header.kind) {
            .data => try self.onData(out, header, payload),
            .headers => try self.onHeaders(out, header, payload),
            .priority => try self.onPriority(out, header, payload),
            .rst_stream => try self.onReset(header, payload),
            .settings => try self.onSettings(out, header, payload),
            .push_promise => return error.ProtocolError,
            .ping => try onPing(out, header, payload),
            .goaway => return if (header.stream == 0) error.PeerLeft else error.ProtocolError,
            .window_update => try self.onWindowUpdate(out, header, payload),
            .continuation => try self.onContinuation(out, header, payload),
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
            try self.reset(out, stream, .cancel);
        }
    }

    /// Counts a frame as one that carries nothing, until `busy` says otherwise.
    fn countIdle(self: *Session) error{EnhanceYourCalm}!void {
        const clock = @import("clock.zig");
        const now = clock.millis();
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

    fn onHeaders(self: *Session, out: *Writer, header: frame.Header, payload: []const u8) Error!void {
        if (header.stream == 0) return error.ProtocolError;
        var fragment = try frame.unpad(header, payload);
        if (header.has(frame.flags.priority)) {
            if (fragment.len < 5) return error.FrameSizeError;
            fragment = fragment[5..];
        }
        const stream = if (self.find(header.stream)) |found| trailers: {
            // They may come after the answer too, one the client did not wait for.
            if (found.ended or !header.has(frame.flags.end_stream)) return error.ProtocolError;
            break :trailers found;
        } else try self.begin(header.stream, header.has(frame.flags.end_stream) and self.wasCut(header.stream));
        stream.block = .empty;
        if (header.has(frame.flags.end_stream)) stream.ended = true;
        try self.collect(stream, fragment);
        if (header.has(frame.flags.end_headers)) return self.headersDone(out, stream);
        self.continuing = stream;
    }

    fn onContinuation(self: *Session, out: *Writer, header: frame.Header, payload: []const u8) Error!void {
        const stream = self.continuing orelse return error.ProtocolError;
        try self.collect(stream, payload);
        if (header.has(frame.flags.end_headers)) try self.headersDone(out, stream);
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
            .refused = self.streams.items.len >= self.config.max_concurrent_streams or self.full(1),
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
        if (stream.gone) return self.close(stream);
        if (stream.refused) return self.reset(out, stream, .refused_stream);
        // Trailers: read and dropped.
        if (stream.state == .headers) {
            stream.fields = decoded;
            stream.max_body = self.config.limits.bodyOf(fieldOf(decoded, ":method"), fieldOf(decoded, ":path"));
            stream.state = .body;
        }
        self.count(stream);
        if (stream.ended and stream.state == .body) try self.answer(out, stream);
    }

    fn onData(self: *Session, out: *Writer, header: frame.Header, payload: []const u8) Error!void {
        if (header.stream == 0) return error.ProtocolError;
        // The connection's window comes back whatever becomes of the bytes.
        if (header.length > 0) try frame.writeWindowUpdate(out, 0, header.length);
        const data = try frame.unpad(header, payload);
        const stream = self.find(header.stream) orelse {
            if (header.stream > self.last_stream) return error.ProtocolError;
            return;
        };
        // Answering: the client ended its side, and the answer waits for a window.
        if (stream.state != .body) return self.reset(out, stream, .stream_closed);
        if (header.has(frame.flags.end_stream)) stream.ended = true;
        if (stream.body.items.len + data.len > stream.max_body) {
            return self.send(out, stream, &message.Response.init(.payload_too_large, ""), false);
        }
        if (self.full(data.len)) {
            logger.debug(module_name, "streams holding {d} bytes, a body refused", .{self.held});
            return self.send(out, stream, &message.Response.init(.service_unavailable, ""), false);
        }
        if (data.len > 0) self.busy();
        stream.pace.received += data.len;
        try stream.body.appendSlice(self.gpa, data);
        self.count(stream);
        if (stream.ended) return self.answer(out, stream);
        if (header.length > 0) try frame.writeWindowUpdate(out, stream.id, header.length);
    }

    /// Runs the request through `respond` and starts writing the answer.
    fn answer(self: *Session, out: *Writer, stream: *Stream) Error!void {
        self.busy();
        const arena = stream.arena.allocator();
        var request = translate.request(arena, stream.fields, stream.body.items, self.config.limits) catch |err| {
            const statuses = @import("protocol/http/status.zig");

            const status: statuses.Status = switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                error.Malformed => return self.reset(out, stream, .protocol_error),
                error.MethodNotAllowed => .method_not_allowed,
                error.HeadTooLarge => .header_fields_too_large,
                error.BadRequest => .bad_request,
            };
            return self.send(out, stream, &message.Response.init(status, ""), false);
        };
        const response = self.respond.call(self.respond.context, arena, &request);
        try self.send(out, stream, &response, request.method.headOnly());
    }

    /// Writes the fields of `response` and as much of its body as the windows take.
    fn send(self: *Session, out: *Writer, stream: *Stream, response: *const message.Response, head_only: bool) Error!void {
        stream.state = .answering;
        stream.drain = .start(self.config.drain_ms);
        const arena = stream.arena.allocator();
        var answered = response.*;
        const body = gather(arena, &answered) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Failed => failed: {
                answered = message.Response.init(.internal_server_error, "");
                break :failed "";
            },
        };
        const list = try translate.ofResponse(arena, &answered, body.len);
        const block = try self.encoder.block(arena, list, self.peer.table_shrunk);
        stream.pending = if (head_only or !answered.status.hasBody()) "" else body;
        try self.writeHeaders(out, stream.id, block, stream.pending.len == 0);
        if (stream.pending.len > @min(self.window, stream.window)) try self.settle(stream);
        try self.flush(out, stream);
    }

    /// The header block in a HEADERS frame and as many CONTINUATION frames as the client's frame size asks.
    fn writeHeaders(self: *Session, out: *Writer, id: u31, block: []const u8, end_stream: bool) Writer.Error!void {
        var rest = block;
        var kind: frame.Type = .headers;
        var first_flags: u8 = if (end_stream) frame.flags.end_stream else 0;
        while (true) {
            const length = @min(rest.len, self.peer.max_frame_size);
            const last = length == rest.len;
            try frame.write(out, kind, first_flags | (if (last) frame.flags.end_headers else 0), id, rest[0..length]);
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
        self.count(stream);
    }

    /// Brings `held` to what `stream` holds now.
    fn count(self: *Session, stream: *Stream) void {
        const now = stream.arena.queryCapacity() + stream.body.capacity;
        self.hold(stream.held, now);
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
            try frame.write(out, .data, if (last) frame.flags.end_stream else 0, stream.id, stream.pending[0..length]);
            self.busy();
            self.window -= @intCast(length);
            stream.window -= @intCast(length);
            stream.pending = stream.pending[length..];
            stream.drain.received += length;
        }
        if (!stream.ended) return self.reset(out, stream, .no_error);
        self.close(stream);
    }

    /// Goes on with every answer the windows held, oldest stream first.
    fn flushAll(self: *Session, out: *Writer) Error!void {
        var index: usize = 0;
        while (index < self.streams.items.len) {
            const stream = self.streams.items[index];
            const before = self.streams.items.len;
            if (stream.state == .answering) try self.flush(out, stream);
            if (self.streams.items.len == before) index += 1;
        }
    }

    fn onPriority(self: *Session, out: *Writer, header: frame.Header, payload: []const u8) Error!void {
        if (header.stream == 0) return error.ProtocolError;
        if (payload.len == 5) return;
        if (self.find(header.stream)) |stream| return self.reset(out, stream, .frame_size_error);
        try frame.writeReset(out, header.stream, .frame_size_error);
    }

    fn onReset(self: *Session, header: frame.Header, payload: []const u8) Error!void {
        if (header.stream == 0) return error.ProtocolError;
        if (payload.len != 4) return error.FrameSizeError;
        if (self.find(header.stream)) |stream| return self.close(stream);
        if (header.stream > self.last_stream) return error.ProtocolError;
    }

    fn onSettings(self: *Session, out: *Writer, header: frame.Header, payload: []const u8) Error!void {
        if (header.stream != 0) return error.ProtocolError;
        if (header.has(frame.flags.ack)) {
            if (payload.len != 0) return error.FrameSizeError;
            return;
        }
        const before: i64 = self.peer.initial_window_size;
        try self.peer.apply(payload);
        const delta = @as(i64, self.peer.initial_window_size) - before;
        for (self.streams.items) |stream| {
            stream.window += delta;
            if (stream.window > frame.max_window) return error.FlowControlError;
        }
        try frame.write(out, .settings, frame.flags.ack, 0, "");
        if (delta > 0) try self.flushAll(out);
    }

    fn onWindowUpdate(self: *Session, out: *Writer, header: frame.Header, payload: []const u8) Error!void {
        if (payload.len != 4) return error.FrameSizeError;
        const increment = std.mem.readInt(u32, payload[0..4], .big) & 0x7fff_ffff;
        if (header.stream == 0) {
            if (increment == 0) return error.ProtocolError;
            self.window += @as(i64, increment);
            if (self.window > frame.max_window) return error.FlowControlError;
            return self.flushAll(out);
        }
        const stream = self.find(header.stream) orelse {
            if (header.stream > self.last_stream) return error.ProtocolError;
            return;
        };
        if (increment == 0) return self.reset(out, stream, .protocol_error);
        stream.window += @as(i64, increment);
        if (stream.window > frame.max_window) return self.reset(out, stream, .flow_control_error);
        if (stream.state == .answering) try self.flush(out, stream);
    }

    fn find(self: *const Session, id: u31) ?*Stream {
        for (self.streams.items) |stream| {
            if (stream.id == id) return stream;
        }
        return null;
    }

    /// Resets the stream with `code` and forgets it.
    fn reset(self: *Session, out: *Writer, stream: *Stream, code: frame.ErrorCode) Writer.Error!void {
        try frame.writeReset(out, stream.id, code);
        if (!stream.ended) {
            self.cut[self.cut_next] = stream.id;
            self.cut_next = (self.cut_next + 1) % cut_streams;
        }
        self.close(stream);
    }

    fn close(self: *Session, stream: *Stream) void {
        for (self.streams.items, 0..) |candidate, index| {
            if (candidate == stream) {
                _ = self.streams.orderedRemove(index);
                break;
            }
        }
        self.destroy(stream);
    }

    fn destroy(self: *Session, stream: *Stream) void {
        self.hold(stream.held, 0);
        stream.body.deinit(self.gpa);
        stream.arena.deinit();
        self.gpa.destroy(stream);
    }
};

/// The value of field `name`; empty without it, which `translate.request` refuses.
fn fieldOf(fields: []const hpack.Field, name: []const u8) []const u8 {
    for (fields) |field| {
        if (std.mem.eql(u8, field.name, name)) return field.value;
    }
    return "";
}

fn onPing(out: *Writer, header: frame.Header, payload: []const u8) Error!void {
    if (header.stream != 0) return error.ProtocolError;
    if (payload.len != 8) return error.FrameSizeError;
    if (header.has(frame.flags.ack)) return;
    try frame.write(out, .ping, frame.flags.ack, 0, payload);
}

/// The whole body of `response`; a stream that fails is `Failed`.
fn gather(arena: Allocator, response: *const message.Response) error{ Failed, OutOfMemory }![]const u8 {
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
