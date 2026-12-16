//! A connected socket read and written through `std.Io.Reader` and `std.Io.Writer`, waiting at most `timeout_ms` for each
//! read or write (0 is no limit): a client that stops halfway through a request, or stops taking the response, frees
//! the thread after that long. Writes never raise SIGPIPE. Must not move once initialized.
const std = @import("std");

const linux = std.os.linux;
const Reader = std.Io.Reader;
const Writer = std.Io.Writer;

pub const Socket = struct {
    handle: linux.fd_t,
    timeout_ms: u32,
    reader: Reader,
    writer: Writer,

    pub fn init(self: *Socket, handle: linux.fd_t, timeout_ms: u32, in: []u8, out: []u8) void {
        self.* = .{
            .handle = handle,
            .timeout_ms = timeout_ms,
            .reader = .{ .vtable = &.{ .stream = stream }, .buffer = in, .seek = 0, .end = 0 },
            .writer = .{ .vtable = &.{ .drain = drain }, .buffer = out },
        };
    }

    fn stream(reader: *Reader, writer: *Writer, limit: std.Io.Limit) Reader.StreamError!usize {
        const self: *Socket = @alignCast(@fieldParentPtr("reader", reader));
        const destination = limit.slice(try writer.writableSliceGreedy(1));
        if (!self.ready(linux.POLL.IN)) return error.ReadFailed;
        const result = linux.read(self.handle, destination.ptr, destination.len);
        if (linux.errno(result) != .SUCCESS) return error.ReadFailed;
        if (result == 0) return error.EndOfStream;
        writer.advance(result);
        return result;
    }

    /// The buffered bytes first; then the first piece of `data` with bytes, the last one counting once per `splat`.
    fn drain(writer: *Writer, data: []const []const u8, splat: usize) Writer.Error!usize {
        const self: *Socket = @alignCast(@fieldParentPtr("writer", writer));
        const buffered = writer.buffered();
        if (buffered.len > 0) return writer.consume(try self.send(buffered));
        for (data[0 .. data.len - 1]) |bytes| {
            if (bytes.len > 0) return self.send(bytes);
        }
        const last = data[data.len - 1];
        if (splat == 0 or last.len == 0) return 0;
        return self.send(last);
    }

    fn send(self: *Socket, bytes: []const u8) Writer.Error!usize {
        if (!self.ready(linux.POLL.OUT)) return error.WriteFailed;
        const result = linux.sendto(self.handle, bytes.ptr, bytes.len, linux.MSG.NOSIGNAL, null, 0);
        if (linux.errno(result) != .SUCCESS) return error.WriteFailed;
        return result;
    }

    /// Whether the socket can be read or written (or was hung up) within `timeout_ms`.
    fn ready(self: *const Socket, events: i16) bool {
        var fds = [_]linux.pollfd{.{ .fd = self.handle, .events = events, .revents = 0 }};
        const limit: i32 = if (self.timeout_ms == 0) -1 else std.math.cast(i32, self.timeout_ms) orelse std.math.maxInt(i32);
        const result = linux.poll(&fds, fds.len, limit);
        return linux.errno(result) == .SUCCESS and result > 0;
    }
};
