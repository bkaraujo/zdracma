const std = @import("std");
const linux = std.os.linux;

const Socket = @import("protocol/http/server/types.zig").Socket;

/// Two connected ends; the caller closes both.
fn pair() ![2]linux.fd_t {
    var fds: [2]i32 = undefined;
    if (linux.errno(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds)) != .SUCCESS) return error.Unexpected;
    return fds;
}

const Ends = struct {
    fds: [2]linux.fd_t,
    in: [16]u8 = undefined,
    out: [4]u8 = undefined,
    socket: Socket = undefined,

    fn open(self: *Ends, timeout_ms: u32) !void {
        self.fds = try pair();
        self.socket.init(self.fds[0], timeout_ms, &self.in, &self.out);
    }

    fn close(self: *Ends) void {
        for (self.fds) |fd| _ = linux.close(fd);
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
    try std.testing.expectEqualStrings("hel", try ends.socket.reader.take(3));
    _ = linux.shutdown(ends.fds[1], linux.SHUT.WR);
    try std.testing.expectEqualStrings("lo", try ends.socket.reader.take(2));
    try std.testing.expectError(error.EndOfStream, ends.socket.reader.takeByte());
}

test "a silent peer fails the read after the timeout, a broken socket at once" {
    var ends = Ends{ .fds = undefined };
    try ends.open(5);
    defer ends.close();
    try std.testing.expectError(error.ReadFailed, ends.socket.reader.takeByte());
    var broken = Ends{ .fds = undefined };
    try broken.open(5);
    defer broken.close();
    const directory: linux.fd_t = @intCast(linux.open("/", .{ .DIRECTORY = true, .CLOEXEC = true }, 0));
    defer _ = linux.close(directory);
    broken.socket.link.fd = directory;
    try std.testing.expectError(error.ReadFailed, broken.socket.reader.takeByte());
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
    var skipped = [_][]const u8{ "", "z" };
    try writer.writeSplatAll(&skipped, 0);
    var repeated = [_][]const u8{"Q"};
    try writer.writeSplatAll(&repeated, 3);
    try writer.flush();
    var got: [64]u8 = undefined;
    try std.testing.expectEqualStrings("abcdefghxyxy12QQQ", got[0..ends.take(&got)]);
}

test "a write fails when the peer is gone or never takes it" {
    var ends = Ends{ .fds = undefined };
    try ends.open(0);
    _ = linux.close(ends.fds[1]);
    try std.testing.expectError(error.WriteFailed, ends.socket.writer.writeAll("abcdefgh"));
    _ = linux.close(ends.fds[0]);
    var full = Ends{ .fds = undefined };
    try full.open(5);
    defer full.close();
    const block: [4096]u8 = @splat(0);
    while (true) full.socket.writer.writeAll(&block) catch break;
}

test "a drain skips empty pieces, and sends nothing for a last piece repeated no times" {
    var ends = Ends{ .fds = undefined };
    try ends.open(std.math.maxInt(u32));
    defer ends.close();
    const writer = &ends.socket.writer;
    try std.testing.expectEqual(2, try writer.vtable.drain(writer, &.{ "", "ab", "c" }, 1));
    try std.testing.expectEqual(0, try writer.vtable.drain(writer, &.{ "", "c" }, 0));
    try std.testing.expectEqual(0, try writer.vtable.drain(writer, &.{ "", "" }, 3));
    try std.testing.expectEqual(1, try writer.vtable.drain(writer, &.{ "", "c" }, 2));
    var got: [8]u8 = undefined;
    try std.testing.expectEqualStrings("abc", got[0..ends.take(&got)]);
}

test "a request that takes too long as a whole fails, however soon each piece comes" {
    const time = @import("time.zig");

    var ends = Ends{ .fds = undefined };
    try ends.open(0);
    defer ends.close();
    ends.socket.pace = .start(60_000);
    ends.put("a");
    try std.testing.expectEqual('a', try ends.socket.reader.takeByte());
    try std.testing.expectEqual(1, ends.socket.pace.received);
    ends.socket.pace.began_ms = time.clock.millis() - 60_001;
    ends.put("b");
    try std.testing.expectError(error.ReadFailed, ends.socket.reader.takeByte());
    // What came gives the request more time.
    ends.socket.pace.received = 80_000;
    try std.testing.expectEqual('b', try ends.socket.reader.takeByte());
    // The wait of a silent read ends with the time of the request.
    ends.socket.pace = .start(5);
    try std.testing.expectError(error.ReadFailed, ends.socket.reader.takeByte());
    ends.socket.pace = .start(60_000);
    ends.socket.timeout_ms = 5;
    try std.testing.expectError(error.ReadFailed, ends.socket.reader.takeByte());
}

test "a socket that may not wait fails instead" {
    var ends = Ends{ .fds = undefined };
    try ends.open(0);
    defer ends.close();
    ends.socket.link.patient = false;
    try std.testing.expectError(error.ReadFailed, ends.socket.reader.takeByte());
}
