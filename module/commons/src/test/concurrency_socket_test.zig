const std = @import("std");
const io = std.testing.io;
const linux = std.os.linux;

const fiber_module = @import("concurrency/fiber.zig");
const Fiber = fiber_module.Fiber;
const reactor_module = @import("concurrency/reactor.zig");
const Reactor = reactor_module.Reactor;
const socket_module = @import("concurrency/socket.zig");
const Socket = socket_module.Socket;
const thread_pool = @import("concurrency/thread_pool.zig");
const ThreadPool = thread_pool.ThreadPool;

const Fixture = struct {
    pool: ThreadPool,
    reactor: Reactor,

    fn init(self: *Fixture, slots: u32) !void {
        self.pool = try ThreadPool.init(std.testing.allocator, io, .{ .size = 1 });
        self.reactor = try Reactor.init(std.testing.allocator, io, &self.pool, .{ .slots = slots });
        try self.pool.start();
        try self.reactor.start();
    }

    fn deinit(self: *Fixture) void {
        self.reactor.deinit();
        self.pool.deinit();
    }
};

/// A connected pair of stream sockets: the first one wrapped, the second one plain.
fn pair(timeout_ms: u32) !struct { Socket, linux.fd_t } {
    var fds: [2]i32 = undefined;
    if (linux.errno(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds)) != .SUCCESS) return error.Pair;
    return .{ try Socket.init(fds[0], timeout_ms), fds[1] };
}

fn put(fd: linux.fd_t, bytes: []const u8) void {
    _ = linux.write(fd, bytes.ptr, bytes.len);
}

fn later(fd: linux.fd_t, bytes: []const u8) !std.Thread {
    return std.Thread.spawn(.{}, struct {
        fn run(to: linux.fd_t, what: []const u8) void {
            std.Io.sleep(io, .fromMilliseconds(20), .awake) catch {};
            put(to, what);
        }
    }.run, .{ fd, bytes });
}

/// Reads from `fd` until `count` bytes came, on its own thread.
const Drain = struct {
    fd: linux.fd_t,
    count: usize,
    got: usize = 0,
    thread: std.Thread = undefined,

    fn start(self: *Drain) !void {
        self.thread = try std.Thread.spawn(.{}, run, .{self});
    }

    fn run(self: *Drain) void {
        // Late, so the writer always fills the socket and waits for the room this reading makes; reading at once, a
        // fast machine can keep up with it and the wait is never taken.
        std.Io.sleep(io, .fromMilliseconds(20), .awake) catch {};
        var chunk: [4096]u8 = undefined;
        while (self.got < self.count) {
            const result = linux.read(self.fd, &chunk, chunk.len);
            if (linux.errno(result) != .SUCCESS or result == 0) return;
            self.got += result;
        }
    }
};

/// A fiber that reads one byte from its socket.
const Reader = struct {
    fiber: Fiber = undefined,
    socket: *Socket,
    got: ?usize = null,
    done: std.Io.Event = .unset,

    fn init(self: *Reader, fixture: *Fixture) !void {
        try self.fiber.init(&fixture.reactor, .{ .body = body, .finished = finished }, .{ .stack_kb = 64 });
    }

    fn body(fiber: *Fiber) void {
        const self: *Reader = @fieldParentPtr("fiber", fiber);
        var byte: [1]u8 = undefined;
        self.got = self.socket.receive(&byte) catch null;
    }

    fn finished(fiber: *Fiber) void {
        const self: *Reader = @fieldParentPtr("fiber", fiber);
        self.done.set(io);
    }

    fn finish(self: *Reader) void {
        self.done.waitUncancelable(io);
        self.fiber.deinit();
    }
};

test "outside a fiber, a read waits for what comes and a write goes out" {
    var socket, const peer = try pair(5000);
    defer socket.close();
    defer _ = linux.close(peer);
    const writer_thread = try later(peer, "hello");
    var buffer: [64]u8 = undefined;
    var reader = socket.reader(&buffer);
    try std.testing.expectEqualStrings("hello", try reader.interface.takeArray(5));
    writer_thread.join();
    var out: [64]u8 = undefined;
    var writer = socket.writer(&out);
    try writer.interface.writeAll("abc");
    try writer.interface.flush();
    var got: [3]u8 = undefined;
    try std.testing.expectEqual(3, linux.read(peer, &got, 3));
    try std.testing.expectEqualStrings("abc", &got);
}

test "a read waits no longer than the timeout, and a closed peer ends the stream" {
    var socket, const peer = try pair(20);
    defer socket.close();
    var byte: [1]u8 = undefined;
    try std.testing.expectError(error.ReadFailed, socket.receive(&byte));
    try std.testing.expectEqual(.timeout, socket.failure);
    _ = linux.close(peer);
    var buffer: [16]u8 = undefined;
    var reader = socket.reader(&buffer);
    try std.testing.expectError(error.EndOfStream, reader.interface.takeByte());
    try std.testing.expectEqual(.closed, socket.failure);
}

test "a descriptor that is no socket fails to read and to write" {
    var fds: [2]linux.fd_t = undefined;
    _ = linux.pipe2(&fds, .{ .CLOEXEC = true });
    var input = try Socket.init(fds[0], 100);
    defer input.close();
    var output = try Socket.init(fds[1], 100);
    defer output.close();
    var byte: [1]u8 = undefined;
    try std.testing.expectError(error.ReadFailed, input.receive(&byte));
    try std.testing.expectEqual(.broken, input.failure);
    try std.testing.expectError(error.WriteFailed, output.send("x"));
    try std.testing.expectEqual(.broken, output.failure);
}

test "a big write waits for room; the writer sends its buffer, slices and patterns" {
    var socket, const peer = try pair(5000);
    defer socket.close();
    defer _ = linux.close(peer);
    const big = try std.testing.allocator.alloc(u8, 256 * 1024);
    defer std.testing.allocator.free(big);
    @memset(big, 'b');
    const total = 5 + big.len + 300_000 + 6;
    var drain = Drain{ .fd = peer, .count = total };
    try drain.start();
    var out: [64]u8 = undefined;
    var writer = socket.writer(&out);
    const w = &writer.interface;
    try w.writeAll("start");
    try w.writeAll(big);
    try w.splatByteAll('x', 300_000);
    try w.flush();
    var parts = [_][]const u8{ "ab", "cd" };
    try w.writeVecAll(&parts);
    try w.flush();
    try std.testing.expectEqual(2, try w.vtable.drain(w, &.{ "ab", "cd" }, 1));
    try std.testing.expectEqual(0, try w.vtable.drain(w, &.{ "", "" }, 0));
    try std.testing.expectEqual(0, try w.vtable.drain(w, &.{""}, 3));
    drain.thread.join();
    try std.testing.expectEqual(total, drain.got);
}

test "in a fiber, a read parks and comes back once something comes" {
    var fixture: Fixture = undefined;
    try fixture.init(2);
    defer fixture.deinit();
    var socket, const peer = try pair(5000);
    defer socket.close();
    defer _ = linux.close(peer);
    var reader = Reader{ .socket = &socket };
    try reader.init(&fixture);
    reader.fiber.run();
    try std.testing.expectEqual(null, reader.got);
    put(peer, "z");
    reader.finish();
    try std.testing.expectEqual(1, reader.got);
}

test "in a fiber, a read whose wait is canceled or cannot park fails" {
    var fixture: Fixture = undefined;
    try fixture.init(1);
    defer fixture.deinit();
    var socket, const peer = try pair(5000);
    defer socket.close();
    defer _ = linux.close(peer);
    var canceled = Reader{ .socket = &socket };
    try canceled.init(&fixture);
    canceled.fiber.run();
    try std.testing.expect(fixture.reactor.cancel(&canceled.fiber.wait));
    canceled.finish();
    try std.testing.expectEqual(null, canceled.got);
    try std.testing.expectEqual(.canceled, socket.failure);

    var holder = reactor_module.Wait{ .task = .{ .run = struct {
        fn run(_: *thread_pool.Task) void {}
    }.run } };
    try fixture.reactor.park(&holder, null, 0);
    var refused = Reader{ .socket = &socket };
    try refused.init(&fixture);
    refused.fiber.run();
    refused.finish();
    try std.testing.expectEqual(.unparked, socket.failure);
    try std.testing.expect(fixture.reactor.cancel(&holder));
}

test "connects to an address, and not to a name that cannot be found" {
    const address = try std.Io.net.IpAddress.parse("127.0.0.1", 0);
    var server = try address.listen(io, .{});
    defer server.deinit(io);
    const port = server.socket.address.getPort();
    var socket = try Socket.connect(io, "localhost", port, 1000);
    defer socket.close();
    const accepted = try server.accept(io);
    defer accepted.close(io);
    try std.testing.expectEqual(3, try socket.send("abc"));
    try std.testing.expectError(error.Unreachable, Socket.connect(io, "not a host", port, 1000));
}

test "a connection is watched by the system, by address or by name" {
    const address = try std.Io.net.IpAddress.parse("127.0.0.1", 0);
    var server = try address.listen(io, .{});
    defer server.deinit(io);
    // Only `localhost` as written skips the lookup of the name.
    for ([_][]const u8{ "127.0.0.1", "LocalHost" }) |host| {
        var socket = try Socket.connect(io, host, server.socket.address.getPort(), 1000);
        defer socket.close();
        try std.testing.expectEqual(1000, socket.timeout_ms);
        var on: u32 = 0;
        var length: linux.socklen_t = @sizeOf(u32);
        _ = linux.getsockopt(socket.fd, linux.SOL.SOCKET, linux.SO.KEEPALIVE, std.mem.asBytes(&on), &length);
        try std.testing.expectEqual(1, on);
        _ = linux.getsockopt(socket.fd, linux.IPPROTO.TCP, linux.TCP.USER_TIMEOUT, std.mem.asBytes(&on), &length);
        try std.testing.expectEqual(60_000, on);
    }
}

test "a write waits no longer than the timeout for room" {
    var socket, const peer = try pair(20);
    defer socket.close();
    defer _ = linux.close(peer);
    const chunk: [64 * 1024]u8 = @splat('w');
    while (socket.send(&chunk)) |_| {} else |err| try std.testing.expectEqual(error.WriteFailed, err);
    try std.testing.expectEqual(.timeout, socket.failure);
}
