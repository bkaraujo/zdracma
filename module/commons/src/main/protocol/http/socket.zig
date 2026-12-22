//! A connected socket read and written through `std.Io.Reader` and `std.Io.Writer`, waiting at most `timeout_ms` for each
//! read or write (0 is no limit): a client that stops halfway through a request, or stops taking the response, frees
//! the connection after that long. The waits are those of `concurrency/socket.zig`: in a fiber they park it and free the
//! thread. Writes never raise SIGPIPE. Must not move once initialized.
const std = @import("std");
const Reader = std.Io.Reader;
const Writer = std.Io.Writer;
const linux = std.os.linux;

const Link = @import("concurrency/socket.zig").Socket;

pub const Socket = struct {
    link: Link,
    reader: Reader,
    writer: Writer,

    pub fn init(self: *Socket, handle: linux.fd_t, timeout_ms: u32, in: []u8, out: []u8) void {
        self.* = .{
            .link = .{ .fd = handle, .timeout_ms = timeout_ms },
            .reader = .{ .vtable = &.{ .stream = stream }, .buffer = in, .seek = 0, .end = 0 },
            .writer = .{ .vtable = &.{ .drain = drain }, .buffer = out },
        };
    }

    fn stream(reader: *Reader, writer: *Writer, limit: std.Io.Limit) Reader.StreamError!usize {
        const self: *Socket = @alignCast(@fieldParentPtr("reader", reader));
        const destination = limit.slice(try writer.writableSliceGreedy(1));
        const result = try self.link.receive(destination);
        if (result == 0) return error.EndOfStream;
        writer.advance(result);
        return result;
    }

    /// The buffered bytes first; then the first piece of `data` with bytes, the last one counting once per `splat`.
    fn drain(writer: *Writer, data: []const []const u8, splat: usize) Writer.Error!usize {
        const self: *Socket = @alignCast(@fieldParentPtr("writer", writer));
        const buffered = writer.buffered();
        if (buffered.len > 0) return writer.consume(try self.link.send(buffered));
        for (data[0 .. data.len - 1]) |bytes| {
            if (bytes.len > 0) return self.link.send(bytes);
        }
        const last = data[data.len - 1];
        if (splat == 0 or last.len == 0) return 0;
        return self.link.send(last);
    }
};
