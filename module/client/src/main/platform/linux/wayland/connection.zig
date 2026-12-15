//! A connection to the Wayland compositor straight on its socket, without `libwayland-client`: requests are written into
//! a buffer and sent with their descriptors; events are read into another and taken one message at a time.
//!
//! The wire format: a message is its object, then its size and opcode in one word, then its arguments in 32-bit words in
//! the host's byte order; a string (with its 0) or an array has its length first and is padded to 4 bytes; descriptors
//! go apart, in order, as `SCM_RIGHTS`. Events and requests have the same format, so the tests' compositor writes its
//! events with `request` too.
const std = @import("std");
const linux = std.os.linux;

pub const Error = error{ Protocol, Disconnected, System, NoDisplay };

/// A descriptor to send with a request; the caller keeps it.
pub const Fd = struct { fd: i32 };
/// The bytes of an `array` argument.
pub const Array = struct { bytes: []const u8 };

const native = @import("builtin").cpu.arch.endian();
const buffer_size = 4096;
/// As `libwayland`: at most 28 descriptors in one message to the socket.
const max_fds = 28;
const control_size = std.mem.alignForward(usize, @sizeOf(linux.cmsghdr) + max_fds * 4, linux.cmsg_align);

/// An event (or, to the tests' compositor, a request): whose, which, and its arguments.
pub const Message = struct {
    object: u32,
    opcode: u16,
    body: []const u8,

    pub fn args(self: Message) Args {
        return .{ .body = self.body };
    }
};

/// The arguments of a message, read in order.
pub const Args = struct {
    body: []const u8,
    at: usize = 0,

    pub fn uint(self: *Args) Error!u32 {
        if (self.body.len - self.at < 4) return error.Protocol;
        const value = std.mem.readInt(u32, self.body[self.at..][0..4], native);
        self.at += 4;
        return value;
    }

    pub fn int(self: *Args) Error!i32 {
        return @bitCast(try self.uint());
    }

    /// Without its 0; empty for a null string.
    pub fn string(self: *Args) Error![]const u8 {
        const bytes = try self.array();
        if (bytes.len == 0) return bytes;
        if (bytes[bytes.len - 1] != 0) return error.Protocol;
        return bytes[0 .. bytes.len - 1];
    }

    pub fn array(self: *Args) Error![]const u8 {
        const len: usize = try self.uint();
        const padded = std.mem.alignForward(usize, len, 4);
        if (self.body.len - self.at < padded) return error.Protocol;
        const bytes = self.body[self.at..][0..len];
        self.at += padded;
        return bytes;
    }
};

/// The bytes of one argument on the wire.
fn wireSize(arg: anytype) usize {
    return switch (@TypeOf(arg)) {
        []const u8 => 4 + std.mem.alignForward(usize, arg.len + 1, 4),
        Array => 4 + std.mem.alignForward(usize, arg.bytes.len, 4),
        Fd => 0,
        else => 4,
    };
}

pub const Connection = struct {
    fd: i32,
    out: [buffer_size]u8 = undefined,
    out_len: usize = 0,
    out_fds: [max_fds]i32 = undefined,
    out_fd_count: usize = 0,
    in: [buffer_size]u8 = undefined,
    in_start: usize = 0,
    in_end: usize = 0,
    in_fds: [max_fds]i32 = undefined,
    in_fd_count: usize = 0,

    /// Closes the socket and the descriptors received and not taken.
    pub fn close(self: *Connection) void {
        for (self.in_fds[0..self.in_fd_count]) |fd| _ = linux.close(fd);
        self.in_fd_count = 0;
        _ = linux.close(self.fd);
    }

    /// Queues a request to `object`; `args` is a tuple of `u32`, `i32`, strings (`[]const u8`), `Array` and `Fd`.
    pub fn request(self: *Connection, object: u32, opcode: u16, args: anytype) Error!void {
        var size: usize = 8;
        var fds: usize = 0;
        inline for (args) |arg| {
            size += wireSize(arg);
            if (@TypeOf(arg) == Fd) fds += 1;
        }
        if (size > 0xFFFF or size > buffer_size) return error.Protocol;
        if (self.out_len + size > buffer_size or self.out_fd_count + fds > max_fds) try self.flush();
        self.word(object);
        self.word(@as(u32, @intCast(size)) << 16 | opcode);
        inline for (args) |arg| self.put(arg);
    }

    fn put(self: *Connection, arg: anytype) void {
        switch (@TypeOf(arg)) {
            []const u8 => self.bytes(arg, 1),
            Array => self.bytes(arg.bytes, 0),
            Fd => {
                self.out_fds[self.out_fd_count] = arg.fd;
                self.out_fd_count += 1;
            },
            i32 => self.word(@bitCast(arg)),
            else => self.word(arg),
        }
    }

    fn word(self: *Connection, value: u32) void {
        std.mem.writeInt(u32, self.out[self.out_len..][0..4], value, native);
        self.out_len += 4;
    }

    /// Its length (with `extra` zeros: 1 for a string's 0), the bytes, and zeros to 4 bytes.
    fn bytes(self: *Connection, data: []const u8, extra: usize) void {
        const len = data.len + extra;
        self.word(@intCast(len));
        @memcpy(self.out[self.out_len..][0..data.len], data);
        const padded = std.mem.alignForward(usize, len, 4);
        @memset(self.out[self.out_len + data.len ..][0 .. padded - data.len], 0);
        self.out_len += padded;
    }

    /// Sends what is queued, the descriptors with the first bytes.
    pub fn flush(self: *Connection) Error!void {
        var sent: usize = 0;
        while (sent < self.out_len) {
            var control: [control_size]u8 align(@alignOf(linux.cmsghdr)) = undefined;
            const iov = [_]std.posix.iovec_const{.{ .base = self.out[sent..].ptr, .len = self.out_len - sent }};
            var message: linux.msghdr_const = .{ .name = null, .namelen = 0, .iov = &iov, .iovlen = 1, .control = null, .controllen = 0, .flags = 0 };
            if (self.out_fd_count > 0) {
                message.control = &control;
                message.controllen = rights(&control, self.out_fds[0..self.out_fd_count]);
            }
            sent += try check(linux.sendmsg(self.fd, &message, linux.MSG.NOSIGNAL));
            self.out_fd_count = 0;
        }
        self.out_len = 0;
    }

    /// Waits for bytes from the compositor and keeps them with the descriptors that came with them.
    pub fn read(self: *Connection) Error!void {
        std.mem.copyForwards(u8, &self.in, self.in[self.in_start..self.in_end]);
        self.in_end -= self.in_start;
        self.in_start = 0;
        if (self.in_end == buffer_size) return error.Protocol;
        var control: [control_size]u8 align(@alignOf(linux.cmsghdr)) = undefined;
        var iov = [_]std.posix.iovec{.{ .base = self.in[self.in_end..].ptr, .len = buffer_size - self.in_end }};
        var message: linux.msghdr = .{
            .name = null,
            .namelen = 0,
            .iov = &iov,
            .iovlen = 1,
            .control = &control,
            .controllen = control.len,
            .flags = 0,
        };
        const received = try check(linux.recvmsg(self.fd, &message, linux.MSG.CMSG_CLOEXEC));
        try self.keepFds(control[0..message.controllen]);
        if (received == 0) return error.Disconnected;
        self.in_end += received;
    }

    /// Keeps the descriptors of the `SCM_RIGHTS` messages in `control`, as `recvmsg` wrote them.
    pub fn keepFds(self: *Connection, control: []const u8) Error!void {
        var at: usize = 0;
        while (control.len - at >= @sizeOf(linux.cmsghdr)) {
            const header = std.mem.bytesToValue(linux.cmsghdr, control[at..][0..@sizeOf(linux.cmsghdr)]);
            if (header.len < @sizeOf(linux.cmsghdr) or header.len > control.len - at) return error.Protocol;
            const data = control[at + @sizeOf(linux.cmsghdr) .. at + header.len];
            for (0..data.len / 4) |n| try self.keepFd(std.mem.readInt(i32, data[4 * n ..][0..4], native));
            at += std.mem.alignForward(usize, header.len, linux.cmsg_align);
        }
    }

    fn keepFd(self: *Connection, fd: i32) Error!void {
        if (self.in_fd_count == max_fds) {
            _ = linux.close(fd);
            return error.Protocol;
        }
        self.in_fds[self.in_fd_count] = fd;
        self.in_fd_count += 1;
    }

    /// The next whole message read, or null until more is read.
    pub fn next(self: *Connection) Error!?Message {
        const available = self.in[self.in_start..self.in_end];
        if (available.len < 8) return null;
        const object = std.mem.readInt(u32, available[0..4], native);
        const second = std.mem.readInt(u32, available[4..8], native);
        const size: usize = second >> 16;
        if (size < 8 or size % 4 != 0) return error.Protocol;
        if (size > available.len) return null;
        self.in_start += size;
        return .{ .object = object, .opcode = @truncate(second), .body = available[8..size] };
    }

    /// The next descriptor received, now the caller's.
    pub fn takeFd(self: *Connection) Error!i32 {
        if (self.in_fd_count == 0) return error.Protocol;
        const fd = self.in_fds[0];
        std.mem.copyForwards(i32, self.in_fds[0 .. self.in_fd_count - 1], self.in_fds[1..self.in_fd_count]);
        self.in_fd_count -= 1;
        return fd;
    }
};

/// One `SCM_RIGHTS` message with `fds` in `control`; its length.
fn rights(control: []u8, fds: []const i32) usize {
    const len = @sizeOf(linux.cmsghdr) + 4 * fds.len;
    const header: linux.cmsghdr = .{ .len = len, .level = linux.SOL.SOCKET, .type = linux.SCM.RIGHTS };
    @memcpy(control[0..@sizeOf(linux.cmsghdr)], std.mem.asBytes(&header));
    for (fds, 0..) |fd, n| std.mem.writeInt(i32, control[@sizeOf(linux.cmsghdr) + 4 * n ..][0..4], fd, native);
    return std.mem.alignForward(usize, len, linux.cmsg_align);
}

/// The result of a system call, or `System` for its error.
pub fn check(rc: usize) Error!usize {
    if (linux.errno(rc) != .SUCCESS) return error.System;
    return rc;
}

/// The compositor's socket: `WAYLAND_DISPLAY` (default `wayland-0`) in `XDG_RUNTIME_DIR`, or the display's own
/// absolute path.
pub fn socketPath(buffer: *[108]u8, runtime: ?[]const u8, display: ?[]const u8) Error![:0]const u8 {
    const name = display orelse "wayland-0";
    const path = if (std.mem.startsWith(u8, name, "/"))
        std.mem.printSentinel(buffer, "{s}", .{name}, 0)
    else
        std.mem.printSentinel(buffer, "{s}/{s}", .{ runtime orelse return error.NoDisplay, name }, 0);
    return path catch error.NoDisplay;
}

/// A connection on the socket at `path`.
pub fn connect(path: [:0]const u8) Error!Connection {
    const fd: i32 = @intCast(try check(linux.socket(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0)));
    var address: linux.sockaddr.un = .{ .path = @splat(0) };
    @memcpy(address.path[0..path.len], path);
    _ = check(linux.connect(fd, &address, @sizeOf(linux.sockaddr.un))) catch {
        _ = linux.close(fd);
        return error.NoDisplay;
    };
    return .{ .fd = fd };
}
