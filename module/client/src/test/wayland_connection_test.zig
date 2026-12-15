const std = @import("std");
const linux = std.os.linux;
const wire = @import("platform/linux/wayland/connection.zig");

const testing = std.testing;

/// Two connections on the two ends of one socket: what one sends, the other reads.
fn pair() ![2]wire.Connection {
    var fds: [2]i32 = undefined;
    _ = try wire.check(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds));
    return .{ .{ .fd = fds[0] }, .{ .fd = fds[1] } };
}

fn receive(c: *wire.Connection) !wire.Message {
    while (true) {
        if (try c.next()) |message| return message;
        try c.read();
    }
}

test "a request goes with its arguments, padded, and its descriptors" {
    var ends = try pair();
    defer for (&ends) |*c| c.close();
    var pipe: [2]i32 = undefined;
    _ = try wire.check(linux.pipe2(&pipe, .{ .CLOEXEC = true }));
    defer _ = linux.close(pipe[0]);
    try ends[0].request(7, 3, .{ @as(u32, 42), @as(i32, -5), @as([]const u8, "xdg_wm_base"), wire.Array{ .bytes = "abcde" }, wire.Fd{ .fd = pipe[1] } });
    try ends[0].flush();
    _ = linux.close(pipe[1]);
    const message = try receive(&ends[1]);
    try testing.expectEqual(7, message.object);
    try testing.expectEqual(3, message.opcode);
    try testing.expectEqual(4 + 4 + 4 + 12 + 4 + 8, message.body.len);
    var args = message.args();
    try testing.expectEqual(42, try args.uint());
    try testing.expectEqual(-5, try args.int());
    try testing.expectEqualStrings("xdg_wm_base", try args.string());
    try testing.expectEqualStrings("abcde", try args.array());
    try testing.expectError(error.Protocol, args.uint());
    const fd = try ends[1].takeFd();
    _ = linux.write(fd, "x", 1);
    _ = linux.close(fd);
    var byte: [1]u8 = undefined;
    try testing.expectEqual(1, linux.read(pipe[0], &byte, 1));
    try testing.expectError(error.Protocol, ends[1].takeFd());
}

test "messages come whole, one at a time" {
    var ends = try pair();
    defer for (&ends) |*c| c.close();
    try testing.expectEqual(null, try ends[1].next());
    try ends[0].request(1, 0, .{});
    try ends[0].request(2, 1, .{@as(u32, 9)});
    try ends[0].flush();
    try ends[0].flush();
    try ends[1].read();
    try testing.expectEqual(1, (try ends[1].next()).?.object);
    const second = (try ends[1].next()).?;
    try testing.expectEqual(2, second.object);
    try testing.expectEqual(1, second.opcode);
    try testing.expectEqual(null, try ends[1].next());
    _ = linux.write(ends[0].fd, "\x01\x00\x00\x00\x00\x00\x0c\x00", 8);
    try ends[1].read();
    try testing.expectEqual(null, try ends[1].next());
    _ = linux.write(ends[0].fd, "\x05\x00\x00\x00", 4);
    try ends[1].read();
    try testing.expectEqual(1, (try ends[1].next()).?.object);
}

test "a message of a wrong size is an error" {
    var ends = try pair();
    defer for (&ends) |*c| c.close();
    _ = linux.write(ends[0].fd, "\x01\x00\x00\x00\x00\x00\x04\x00", 8);
    try ends[1].read();
    try testing.expectError(error.Protocol, ends[1].next());
    var odd = try pair();
    defer for (&odd) |*c| c.close();
    _ = linux.write(odd[0].fd, "\x01\x00\x00\x00\x00\x00\x0a\x00", 8);
    try odd[1].read();
    try testing.expectError(error.Protocol, odd[1].next());
}

test "a message larger than the buffer is an error" {
    var ends = try pair();
    defer for (&ends) |*c| c.close();
    var big: [4096]u8 = @splat(0);
    big[6] = 0xF0;
    big[7] = 0xFF;
    _ = linux.write(ends[0].fd, &big, big.len);
    try testing.expectError(error.Protocol, receive(&ends[1]));
    try testing.expectError(error.Protocol, ends[0].request(1, 0, .{@as([]const u8, &big)}));
}

test "the arguments must fit the message" {
    var args: wire.Args = .{ .body = &.{ 0, 0, 0, 0 } };
    try testing.expectEqualStrings("", try args.string());
    var unended: wire.Args = .{ .body = &.{ 2, 0, 0, 0, 'a', 'b', 0, 0 } };
    try testing.expectError(error.Protocol, unended.string());
    var short: wire.Args = .{ .body = &.{ 8, 0, 0, 0, 'a', 'b', 0, 0 } };
    try testing.expectError(error.Protocol, short.array());
}

test "a closed compositor is a disconnection" {
    var ends = try pair();
    defer ends[1].close();
    ends[0].close();
    try testing.expectError(error.Disconnected, ends[1].read());
    try ends[1].request(1, 0, .{});
    try testing.expectError(error.System, ends[1].flush());
}

test "a full buffer is sent before the next request" {
    var ends = try pair();
    defer for (&ends) |*c| c.close();
    for (0..300) |n| try ends[0].request(@intCast(n), 0, .{ @as(u32, 1), @as(u32, 2) });
    try testing.expect(ends[0].out_len < 300 * 16);
    try ends[0].flush();
    var count: usize = 0;
    while (count < 300) : (count += 1) try testing.expectEqual(count, (try receive(&ends[1])).object);
}

test "more descriptors than one message takes are sent apart, and too many received are an error" {
    var ends = try pair();
    defer for (&ends) |*c| c.close();
    var pipe: [2]i32 = undefined;
    _ = try wire.check(linux.pipe2(&pipe, .{ .CLOEXEC = true }));
    defer for (pipe) |fd| {
        _ = linux.close(fd);
    };
    for (0..29) |_| try ends[0].request(1, 0, .{wire.Fd{ .fd = pipe[0] }});
    try ends[0].flush();
    try ends[1].read();
    try testing.expectEqual(28, ends[1].in_fd_count);
    try testing.expectError(error.Protocol, ends[1].read());
}

test "a malformed control message is an error" {
    var c: wire.Connection = .{ .fd = -1 };
    var control: [@sizeOf(linux.cmsghdr)]u8 = undefined;
    const short: linux.cmsghdr = .{ .len = 2, .level = linux.SOL.SOCKET, .type = linux.SCM.RIGHTS };
    @memcpy(&control, std.mem.asBytes(&short));
    try testing.expectError(error.Protocol, c.keepFds(&control));
    const long: linux.cmsghdr = .{ .len = 64, .level = linux.SOL.SOCKET, .type = linux.SCM.RIGHTS };
    @memcpy(&control, std.mem.asBytes(&long));
    try testing.expectError(error.Protocol, c.keepFds(&control));
}

test "the socket is the display in the runtime directory, or its own path" {
    var buffer: [108]u8 = undefined;
    const long: [120]u8 = @splat('a');
    try testing.expectEqualStrings("/run/user/1000/wayland-0", try wire.socketPath(&buffer, "/run/user/1000", null));
    try testing.expectEqualStrings("/run/user/1000/wayland-1", try wire.socketPath(&buffer, "/run/user/1000", "wayland-1"));
    try testing.expectEqualStrings("/tmp/w", try wire.socketPath(&buffer, null, "/tmp/w"));
    try testing.expectError(error.NoDisplay, wire.socketPath(&buffer, null, "wayland-0"));
    try testing.expectError(error.NoDisplay, wire.socketPath(&buffer, &long, null));
}

test "a connection on the compositor's socket, and none where there is none" {
    var buffer: [108]u8 = undefined;
    const path = try std.mem.printSentinel(&buffer, "/tmp/zdracma-wayland-test-{d}", .{linux.getpid()}, 0);
    _ = linux.unlink(path);
    const server: i32 = @intCast(try wire.check(linux.socket(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0)));
    defer _ = linux.close(server);
    var address: linux.sockaddr.un = .{ .path = @splat(0) };
    @memcpy(address.path[0..path.len], path);
    _ = try wire.check(linux.bind(server, @ptrCast(&address), @sizeOf(linux.sockaddr.un)));
    defer _ = linux.unlink(path);
    _ = try wire.check(linux.listen(server, 1));
    var c = try wire.connect(path);
    c.close();
    try testing.expectError(error.NoDisplay, wire.connect("/tmp/zdracma-no-such-socket"));
    try testing.expectError(error.System, wire.check(@bitCast(@as(isize, -9))));
}
