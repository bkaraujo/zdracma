//! A compositor that is not real on the other end of a socket: it writes events for the window to read and reads the
//! requests the window sent, one by one, checking which they are.
const std = @import("std");
const linux = std.os.linux;
const wire = @import("platform/linux/wayland/connection.zig");
const windows = @import("platform/linux/wayland/window.zig");

pub const Compositor = struct {
    end: wire.Connection,

    /// Queues an event of `object`; `flush` sends them.
    pub fn event(self: *Compositor, object: u32, opcode: u16, args: anytype) !void {
        try self.end.request(object, opcode, args);
    }

    pub fn flush(self: *Compositor) !void {
        try self.end.flush();
    }

    /// Sends what is queued, lets the window handle it and sends its answers.
    pub fn deliver(self: *Compositor, window: *windows.Window) !void {
        try self.end.flush();
        try window.wait();
        try window.connection.flush();
    }

    /// The next request the window sent, which must be `opcode` of `object`.
    pub fn expect(self: *Compositor, object: u32, opcode: u16) !wire.Args {
        const message = try self.any();
        std.testing.expectEqual(object, message.object) catch |err| {
            std.debug.print("request {d} of object {d}\n", .{ message.opcode, message.object });
            return err;
        };
        try std.testing.expectEqual(opcode, message.opcode);
        return message.args();
    }

    /// The next request the window sent; a test that waits for one that never comes fails instead of hanging.
    pub fn any(self: *Compositor) !wire.Message {
        while (true) {
            if (try self.end.next()) |message| return message;
            var fds = [_]linux.pollfd{.{ .fd = self.end.fd, .events = linux.POLL.IN, .revents = 0 }};
            if (try wire.check(linux.poll(&fds, 1, 2000)) == 0) return error.NoRequest;
            try self.end.read();
        }
    }

    /// Whether the window sent nothing more.
    pub fn quiet(self: *Compositor) !bool {
        if (try self.end.next() != null) return false;
        var fds = [_]linux.pollfd{.{ .fd = self.end.fd, .events = linux.POLL.IN, .revents = 0 }};
        return try wire.check(linux.poll(&fds, 1, 0)) == 0;
    }

    pub fn close(self: *Compositor) void {
        self.end.close();
    }
};

/// A window and the compositor it talks to.
pub fn pair(title: []const u8) !struct { windows.Window, Compositor } {
    var fds: [2]i32 = undefined;
    _ = try wire.check(linux.socketpair(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0, &fds));
    return .{ .init(.{ .fd = fds[0] }, title), .{ .end = .{ .fd = fds[1] } } };
}
