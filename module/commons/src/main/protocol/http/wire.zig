//! A connected stream of `std.Io.net` read and written through `std.Io.Reader` and `std.Io.Writer`, each read and each
//! write waiting at most `timeout_ms` (0 is no limit): a server that stops answering frees the caller after that long.
//! It goes through `std.Io`, so it works wherever the client runs (Linux, Windows, Android). Must not move once
//! initialized.
const std = @import("std");
const Io = std.Io;
const Reader = Io.Reader;
const Writer = Io.Writer;

/// The most one write sends.
const chunk = 16 * 1024;

/// The client's end of a connection. It owns the stream, closed by `close`; the buffers are the caller's.
pub const Wire = struct {
    io: Io,
    stream: Io.net.Stream,
    timeout: Io.Timeout,
    reader: Reader,
    writer: Writer,
    /// Why the last read or write failed: `Timeout`, or the error of the system.
    failure: ?anyerror = null,

    // parameters: 6
    pub fn init(self: *Wire, io: Io, stream: Io.net.Stream, timeout_ms: u32, in: []u8, out: []u8) void {
        self.* = .{
            .io = io,
            .stream = stream,
            .timeout = if (timeout_ms == 0) .none else .{ .duration = .{ .raw = .fromMilliseconds(timeout_ms), .clock = .awake } },
            .reader = .{ .vtable = &.{ .stream = read }, .buffer = in, .seek = 0, .end = 0 },
            .writer = .{ .vtable = &.{ .drain = drain }, .buffer = out },
        };
    }

    pub fn close(self: *Wire) void {
        self.stream.close(self.io);
    }

    fn read(reader: *Reader, writer: *Writer, limit: Io.Limit) Reader.StreamError!usize {
        const self: *Wire = @alignCast(@fieldParentPtr("reader", reader));
        var data = [1][]u8{limit.slice(try writer.writableSliceGreedy(1))};
        const result = self.operate(.{ .net_read = .{ .socket_handle = self.stream.socket.handle, .data = &data } }) orelse
            return error.ReadFailed;
        const done = result.net_read catch |err| {
            self.failure = err;
            return error.ReadFailed;
        };
        if (done.data_len == 0) return error.EndOfStream;
        writer.advance(done.data_len);
        return done.data_len;
    }

    /// The buffered bytes first; then the first piece of `data` with bytes, the last one counting once per `splat`.
    fn drain(writer: *Writer, data: []const []const u8, splat: usize) Writer.Error!usize {
        const self: *Wire = @alignCast(@fieldParentPtr("writer", writer));
        const buffered = writer.buffered();
        if (buffered.len > 0) return writer.consume(try self.send(buffered));
        for (data[0 .. data.len - 1]) |bytes| {
            if (bytes.len > 0) return self.send(bytes);
        }
        const last = data[data.len - 1];
        if (splat == 0 or last.len == 0) return 0;
        return self.send(last);
    }

    /// Writes at most `chunk` bytes of `bytes`: the timeout bounds the wait for room, and a write of more could block
    /// longer than it.
    fn send(self: *Wire, bytes: []const u8) Writer.Error!usize {
        const pieces = [1][]const u8{bytes[0..@min(bytes.len, chunk)]};
        const result = self.operate(.{ .net_write = .{ .socket_handle = self.stream.socket.handle, .data = &pieces } }) orelse
            return error.WriteFailed;
        return result.net_write catch |err| {
            self.failure = err;
            return error.WriteFailed;
        };
    }

    /// `operation`, given up after the timeout; null when it did not complete.
    // unwraps: 1
    fn operate(self: *Wire, operation: Io.Operation) ?Io.Operation.Result {
        var storage: [1]Io.Operation.Storage = undefined;
        var batch: Io.Batch = .init(&storage);
        batch.addAt(0, operation);
        batch.awaitConcurrent(self.io, self.timeout) catch |err| {
            batch.cancel(self.io);
            self.failure = err;
            return null;
        };
        // The batch completed: its one operation is there.
        return (batch.next() orelse unreachable).result;
    }
};
