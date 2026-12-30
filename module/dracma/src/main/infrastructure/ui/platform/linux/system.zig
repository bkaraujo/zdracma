//! The Linux system calls the window needs, straight from `std.os.linux` (no libc): the Wayland socket, with descriptors
//! sent and received beside the bytes, memory shared through a file in memory, the pipes of the clipboard and the
//! clock. All the decisions are elsewhere.
// coverage: off
const std = @import("std");
const linux = std.os.linux;

const buffers = @import("infrastructure/ui/platform/linux/buffers.zig");
const clipboard = @import("infrastructure/ui/platform/linux/clipboard.zig");
const xcursor = @import("infrastructure/ui/platform/linux/xcursor.zig");

/// What the socket calls fail with: `Closed` when the compositor hung up, `SystemError` for any errno.
pub const Error = error{ SystemError, Closed, TooManyFds, PathTooLong };

/// How many descriptors one send or receive carries (the protocol allows 28).
pub const max_fds = 16;
/// The bytes of the header before the descriptors of a control message.
const cmsg_header = @sizeOf(linux.cmsghdr);
/// The bytes of a control message that carries `max_fds` descriptors.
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

/// The socket to the display server, of Wayland or of X11; whoever opened it closes it.
pub const Connection = struct {
    fd: i32,
    /// The descriptor of the app (`App.woken`), watched along with the socket.
    woken: i32 = -1,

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
            const iov: [1]std.posix.iovec_const = .{.{ .base = bytes[sent..].ptr, .len = bytes.len - sent }};
            const message: linux.msghdr_const = .{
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

    /// Waits for something to read on the socket or on `other` (a pipe, -1 for none), up to `timeout_ms` (negative:
    /// forever), or for SIGINT or SIGTERM while the server blocks them: which has it (an `other` that hung up counts as
    /// readable).
    pub fn wait(self: Connection, other: i32, timeout_ms: i32) Error!Ready {
        const process = @import("commons/process.zig");
        // A negative descriptor is left out by `poll`.
        var fds = [4]linux.pollfd{
            .{ .fd = self.fd, .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = other, .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = process.signals.handle(), .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = self.woken, .events = linux.POLL.IN, .revents = 0 },
        };
        _ = try again(linux.poll, .{ &fds, fds.len, timeout_ms });
        if (fds[3].revents != 0) acknowledge(self.woken);
        return .{ .socket = fds[0].revents != 0, .other = fds[1].revents != 0, .interrupted = fds[2].revents != 0, .woken = fds[3].revents != 0 };
    }

    /// What `wait` found: the socket or `other` readable, a SIGINT or SIGTERM, or the app woken by its descriptor.
    pub const Ready = struct { socket: bool, other: bool, interrupted: bool, woken: bool = false };

    /// Empties the event descriptor that woke the loop.
    fn acknowledge(fd: i32) void {
        var count: u64 = 0;
        _ = linux.read(fd, std.mem.asBytes(&count), @sizeOf(u64));
    }

    /// What `receive` read: the bytes in the buffer, and the descriptors that came (the caller's to close).
    pub const Received = struct { bytes: usize, fds: []i32 };

    /// Reads what is there into `buffer`, and the descriptors into `fds`; `Closed` when the compositor hung up.
    pub fn receive(self: Connection, buffer: []u8, fds: *[max_fds]i32) Error!Received {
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
        return .{ .bytes = got, .fds = received(control[0..message.controllen], fds) };
    }

    fn received(control: []const u8, into: *[max_fds]i32) []i32 {
        if (control.len < cmsg_header) return into[0..0];
        const header: *const linux.cmsghdr = @ptrCast(@alignCast(control.ptr));
        if (header.level != linux.SOL.SOCKET or header.type != linux.SCM.RIGHTS) return into[0..0];
        const data = control[cmsg_header..@min(header.len, control.len)];
        const fds = std.mem.bytesAsSlice(i32, data[0 .. data.len - data.len % 4]);
        for (fds, 0..) |fd, at| into[at] = fd;
        return into[0..fds.len];
    }
};

/// Milliseconds of a clock that only goes forward.
pub fn now() i64 {
    return @import("commons/time.zig").clock.millis();
}

/// Reads what the pipe has into `buffer`: 0 at its end; an error is the end too.
pub fn readPipe(fd: i32, buffer: []u8) usize {
    return again(linux.read, .{ fd, buffer.ptr, buffer.len }) catch 0;
}

/// Only gives `files` a context to point to: its functions ignore it.
var files_context: u8 = 0;

/// The descriptors of the clipboard.
pub const files: clipboard.Files = .{ .context = &files_context, .closeFn = closeFd, .pipeFn = pipe, .writeFn = writeAll };

fn closeFd(_: *anyopaque, fd: i32) void {
    _ = linux.close(fd);
}

fn pipe(_: *anyopaque) error{PipeFailed}![2]i32 {
    var ends: [2]i32 = undefined;
    if (linux.errno(linux.pipe2(&ends, .{ .CLOEXEC = true })) != .SUCCESS) return error.PipeFailed;
    return ends;
}

/// How long a program that asked for the clipboard may leave its pipe full before the rest is given up.
const paste_ms = 1_000;

/// A reader that went away ends the writing (Zig's start code ignores `SIGPIPE`). The window is drawn by this thread,
/// so a reader that does not read is waited for at most `paste_ms` at a time.
fn writeAll(_: *anyopaque, fd: i32, bytes: []const u8) void {
    defer _ = linux.close(fd);
    var flags: linux.O = @bitCast(@as(u32, @intCast(linux.fcntl(fd, linux.F.GETFL, 0))));
    flags.NONBLOCK = true;
    _ = linux.fcntl(fd, linux.F.SETFL, @as(u32, @bitCast(flags)));
    var done: usize = 0;
    while (done < bytes.len) {
        var ready = [_]linux.pollfd{.{ .fd = fd, .events = linux.POLL.OUT, .revents = 0 }};
        if ((again(linux.poll, .{ &ready, ready.len, paste_ms }) catch return) == 0) return;
        done += again(linux.write, .{ fd, bytes[done..].ptr, bytes.len - done }) catch return;
    }
}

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

/// Files bigger than this are not read: a cursor theme's file is far smaller.
const largest_file = 8 << 20;
/// Only gives `reader` a context to point to: `readFile` ignores it.
var reader_context: u8 = 0;

/// The files of the cursor themes.
pub const reader: xcursor.Reader = .{ .context = &reader_context, .readFn = readFile };

/// The whole file at `path` in `a`; null when it cannot be opened or read, or is too big.
fn readFile(_: *anyopaque, a: std.mem.Allocator, path: []const u8) ?[]u8 {
    var name: [std.fs.max_path_bytes:0]u8 = undefined;
    if (path.len >= name.len) return null;
    @memcpy(name[0..path.len], path);
    name[path.len] = 0;
    const fd: i32 = @intCast(again(linux.open, .{ &name, linux.O{ .CLOEXEC = true }, @as(linux.mode_t, 0) }) catch return null);
    defer _ = linux.close(fd);
    var bytes: std.ArrayList(u8) = .empty;
    var chunk: [65536]u8 = undefined;
    while (true) {
        const got = again(linux.read, .{ fd, &chunk, chunk.len }) catch return null;
        if (got == 0) return bytes.items;
        if (bytes.items.len + got > largest_file) return null;
        bytes.appendSlice(a, chunk[0..got]) catch return null;
    }
}
