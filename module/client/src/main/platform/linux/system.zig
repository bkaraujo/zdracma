//! The Linux system calls the window needs, straight from `std.os.linux` (no libc): the Wayland socket, with descriptors
//! sent and received beside the bytes, and memory shared through a file in memory. All the decisions are elsewhere.
// coverage: off
const std = @import("std");
const linux = std.os.linux;
const buffers = @import("platform/linux/buffers.zig");

pub const Error = error{ SystemError, Closed, TooManyFds, PathTooLong };

/// How many descriptors one send or receive carries (the protocol allows 28).
const max_fds = 16;
const cmsg_header = @sizeOf(linux.cmsghdr);
const control_size = cmsg_header + max_fds * @sizeOf(i32);

fn check(rc: usize) Error!usize {
    return switch (linux.errno(rc)) {
        .SUCCESS => rc,
        else => error.SystemError,
    };
}

/// `rc` of a call that an interrupt can cut short, made again until it does not.
fn again(comptime call: anytype, args: anytype) Error!usize {
    while (true) {
        const rc = @call(.auto, call, args);
        if (linux.errno(rc) != .INTR) return check(rc);
    }
}

pub const Connection = struct {
    fd: i32,

    /// `$XDG_RUNTIME_DIR/<display>`, or `display` itself when it is an absolute path.
    pub fn open(runtime_dir: []const u8, display: []const u8) Error!Connection {
        var address: linux.sockaddr.un = .{ .path = @splat(0) };
        try fillPath(&address.path, runtime_dir, display);
        const fd: i32 = @intCast(try check(linux.socket(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0)));
        errdefer _ = linux.close(fd);
        _ = try check(linux.connect(fd, &address, @sizeOf(linux.sockaddr.un)));
        return .{ .fd = fd };
    }

    fn fillPath(into: []u8, directory: []const u8, display: []const u8) Error!void {
        const absolute = std.mem.startsWith(u8, display, "/");
        const length = if (absolute) display.len else directory.len + 1 + display.len;
        if (length >= into.len) return error.PathTooLong;
        if (absolute) return @memcpy(into[0..length], display);
        @memcpy(into[0..directory.len], directory);
        into[directory.len] = '/';
        @memcpy(into[directory.len + 1 ..][0..display.len], display);
    }

    pub fn close(self: Connection) void {
        _ = linux.close(self.fd);
    }

    /// All of `bytes`, with `fds` (which are closed afterwards: the compositor has its own copies).
    pub fn send(self: Connection, bytes: []const u8, fds: []const i32) Error!void {
        defer for (fds) |fd| {
            _ = linux.close(fd);
        };
        if (fds.len > max_fds) return error.TooManyFds;
        var control: [control_size]u8 align(@alignOf(linux.cmsghdr)) = undefined;
        var sent: usize = 0;
        while (sent < bytes.len) {
            const first = sent == 0 and fds.len > 0;
            var iov: [1]std.posix.iovec_const = .{.{ .base = bytes[sent..].ptr, .len = bytes.len - sent }};
            var message: linux.msghdr_const = .{
                .name = null,
                .namelen = 0,
                .iov = &iov,
                .iovlen = 1,
                .control = if (first) &control else null,
                .controllen = if (first) fill(&control, fds) else 0,
                .flags = 0,
            };
            sent += try again(linux.sendmsg, .{ self.fd, &message, linux.MSG.NOSIGNAL });
        }
    }

    /// An `SCM_RIGHTS` header and the descriptors after it; the length of what is used.
    fn fill(control: []u8, fds: []const i32) usize {
        const length = cmsg_header + fds.len * @sizeOf(i32);
        const header: *linux.cmsghdr = @ptrCast(@alignCast(control.ptr));
        header.* = .{ .len = length, .level = linux.SOL.SOCKET, .type = linux.SCM.RIGHTS };
        @memcpy(control[cmsg_header..length], std.mem.sliceAsBytes(fds));
        return length;
    }

    /// Waits for something to read, up to `timeout_ms` (negative: forever); false when the time ran out.
    pub fn wait(self: Connection, timeout_ms: i32) Error!bool {
        var fds = [1]linux.pollfd{.{ .fd = self.fd, .events = linux.POLL.IN }};
        const ready = try again(linux.poll, .{ &fds, 1, timeout_ms });
        return ready > 0;
    }

    /// Reads what is there into `buffer`; `Closed` when the compositor hung up. Descriptors that come are closed:
    /// the window asks for none.
    pub fn receive(self: Connection, buffer: []u8) Error!usize {
        var control: [control_size]u8 align(@alignOf(linux.cmsghdr)) = undefined;
        var iov: [1]std.posix.iovec = .{.{ .base = buffer.ptr, .len = buffer.len }};
        var message: linux.msghdr = .{
            .name = null,
            .namelen = 0,
            .iov = &iov,
            .iovlen = 1,
            .control = &control,
            .controllen = control.len,
            .flags = 0,
        };
        const got = try again(linux.recvmsg, .{ self.fd, &message, linux.MSG.CMSG_CLOEXEC });
        if (got == 0) return error.Closed;
        closeReceived(control[0..message.controllen]);
        return got;
    }

    fn closeReceived(control: []const u8) void {
        if (control.len < cmsg_header) return;
        const header: *const linux.cmsghdr = @ptrCast(@alignCast(control.ptr));
        if (header.level != linux.SOL.SOCKET or header.type != linux.SCM.RIGHTS) return;
        const data = control[cmsg_header..@min(header.len, control.len)];
        for (std.mem.bytesAsSlice(i32, data[0 .. data.len - data.len % 4])) |fd| _ = linux.close(fd);
    }
};

/// A file in memory, mapped to be drawn in, and the view of it. The descriptor goes to the compositor.
pub fn createShm(_: *anyopaque, bytes: usize) error{ShmFailed}!buffers.Mapping {
    const rc = linux.memfd_create("dracma", linux.MFD.CLOEXEC);
    if (linux.errno(rc) != .SUCCESS) return error.ShmFailed;
    const fd: i32 = @intCast(rc);
    errdefer _ = linux.close(fd);
    if (linux.errno(linux.ftruncate(fd, @intCast(bytes))) != .SUCCESS) return error.ShmFailed;
    const address = linux.mmap(null, bytes, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, fd, 0);
    if (linux.errno(address) != .SUCCESS) return error.ShmFailed;
    const pixels: [*]u32 = @ptrFromInt(address);
    return .{ .fd = fd, .pixels = pixels[0 .. bytes / @sizeOf(u32)] };
}

pub fn destroyShm(_: *anyopaque, pixels: []u32) void {
    _ = linux.munmap(@ptrCast(pixels.ptr), pixels.len * @sizeOf(u32));
}
