const std = @import("std");
const linux = std.os.linux;
const net = std.Io.net;
const testing = std.testing;

const Socket = @import("protocol/http/client/types.zig").Socket;

/// The two ends of a pair of sockets: the client's on the first, the test on the second.
const Ends = struct {
    fds: [2]linux.fd_t,
    in: [16]u8 = undefined,
    out: [4]u8 = undefined,
    socket: Socket = undefined,

    fn open(self: *Ends, timeout_ms: u32) !void {
        var fds: [2]i32 = undefined;
        if (linux.errno(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds)) != .SUCCESS) return error.Unexpected;
        self.fds = fds;
        const stream: net.Stream = .{ .socket = .{ .handle = fds[0], .address = .{ .ip4 = .loopback(0) } } };
        self.socket.init(testing.io, stream, timeout_ms, &self.in, &self.out);
    }

    fn close(self: *Ends) void {
        self.socket.close();
        _ = linux.close(self.fds[1]);
    }

    fn put(self: *Ends, bytes: []const u8) void {
        _ = linux.write(self.fds[1], bytes.ptr, bytes.len);
    }

    fn take(self: *Ends, into: []u8) usize {
        return linux.read(self.fds[1], into.ptr, into.len);
    }
};

test "reads what arrives, then ends with the stream" {
    var ends = Ends{ .fds = undefined };
    try ends.open(0);
    defer ends.close();
    ends.put("hello");
    try testing.expectEqualStrings("hel", try ends.socket.reader.take(3));
    _ = linux.shutdown(ends.fds[1], linux.SHUT.WR);
    try testing.expectEqualStrings("lo", try ends.socket.reader.take(2));
    try testing.expectError(error.EndOfStream, ends.socket.reader.takeByte());
}

test "a silent peer fails the read after the timeout, a broken socket at once" {
    var ends = Ends{ .fds = undefined };
    try ends.open(20);
    defer ends.close();
    try testing.expectError(error.ReadFailed, ends.socket.reader.takeByte());
    try testing.expectEqual(error.Timeout, ends.socket.failure.?);
    // A peer that resets the connection.
    const address: net.IpAddress = .{ .ip4 = .loopback(0) };
    var listener = try address.listen(testing.io, .{});
    defer listener.deinit(testing.io);
    const near = try listener.socket.address.connect(testing.io, .{ .mode = .stream });
    const far = try listener.accept(testing.io);
    const linger = std.posix.linger{ .onoff = 1, .linger = 0 };
    try std.posix.setsockopt(far.socket.handle, std.posix.SOL.SOCKET, std.posix.SO.LINGER, std.mem.asBytes(&linger));
    far.close(testing.io);
    var in: [16]u8 = undefined;
    var out: [16]u8 = undefined;
    var reset: Socket = undefined;
    reset.init(testing.io, near, 1000, &in, &out);
    defer reset.close();
    try testing.expectError(error.ReadFailed, reset.reader.takeByte());
    try testing.expectEqual(error.ConnectionResetByPeer, reset.failure.?);
}

test "writes the buffer, the pieces and the repeated last piece" {
    var ends = Ends{ .fds = undefined };
    try ends.open(0);
    defer ends.close();
    const writer = &ends.socket.writer;
    try writer.writeAll("abcdefgh");
    try writer.splatBytesAll("xy", 2);
    var pieces = [_][]const u8{ "", "12", "" };
    try writer.writeVecAll(&pieces);
    var repeated = [_][]const u8{"Q"};
    try writer.writeSplatAll(&repeated, 3);
    try writer.flush();
    try testing.expectEqual(2, try writer.vtable.drain(writer, &.{ "", "ab", "c" }, 1));
    var got: [64]u8 = undefined;
    try testing.expectEqualStrings("abcdefghxyxy12QQQab", got[0..ends.take(&got)]);
    try testing.expectEqual(0, try writer.vtable.drain(writer, &.{ "", "c" }, 0));
    try testing.expectEqual(0, try writer.vtable.drain(writer, &.{ "", "" }, 3));
}

test "a write fails when the peer is gone or never takes it" {
    var gone = Ends{ .fds = undefined };
    try gone.open(0);
    _ = linux.close(gone.fds[1]);
    try testing.expectError(error.WriteFailed, gone.socket.writer.writeAll("abcdefgh"));
    gone.socket.close();
    var full = Ends{ .fds = undefined };
    try full.open(20);
    defer full.close();
    const block: [64 * 1024]u8 = @splat(0);
    while (true) full.socket.writer.writeAll(&block) catch break;
    try testing.expectEqual(error.Timeout, full.socket.failure.?);
}
