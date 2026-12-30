//! What the X11 window needs of the system beyond the Wayland one's (`platform/linux/system.zig`, whose socket calls,
//! memory and clock it uses): the server's socket, the cookie of `Xauthority` and the name of the machine.
// coverage: off
const std = @import("std");
const linux = std.os.linux;

const system = @import("infrastructure/ui/platform/linux/system.zig");

/// Why the server's socket did not open; `SystemError` is any errno.
pub const Error = error{ SystemError, PathTooLong };

/// The server of display `number`: the abstract socket first (what Xorg and Xwayland listen on), then the file.
pub fn connect(number: u32) Error!system.Connection {
    var name: [64]u8 = undefined;
    const path = std.fmt.bufPrint(&name, "/tmp/.X11-unix/X{d}", .{number}) catch return error.PathTooLong;
    return open(path, true) catch open(path, false);
}

fn open(path: []const u8, abstract: bool) Error!system.Connection {
    var address: linux.sockaddr.un = .{ .path = @splat(0) };
    const skip: usize = @intFromBool(abstract);
    if (skip + path.len >= address.path.len) return error.PathTooLong;
    @memcpy(address.path[skip..][0..path.len], path);
    const length: linux.socklen_t = @intCast(@offsetOf(linux.sockaddr.un, "path") + path.len + 1);
    const rc = linux.socket(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0);
    if (linux.errno(rc) != .SUCCESS) return error.SystemError;
    const fd: i32 = @intCast(rc);
    if (linux.errno(linux.connect(fd, &address, length)) != .SUCCESS) {
        _ = linux.close(fd);
        return error.SystemError;
    }
    return .{ .fd = fd };
}

/// The `MIT-MAGIC-COOKIE-1` of display `number` in `$XAUTHORITY` (or `~/.Xauthority`), copied to `a`; null with none.
pub fn cookie(a: std.mem.Allocator, environment: *const std.process.Environ.Map, number: u32) ?[]const u8 {
    var name: [std.fs.max_path_bytes]u8 = undefined;
    const path = environment.get("XAUTHORITY") orelse home: {
        const home = environment.get("HOME") orelse return null;
        break :home std.fmt.bufPrint(&name, "{s}/.Xauthority", .{home}) catch return null;
    };
    const file = system.reader.readFn(system.reader.context, a, path) orelse return null;
    var host: linux.utsname = undefined;
    if (linux.errno(linux.uname(&host)) != .SUCCESS) return null;
    const nodename = std.mem.sliceTo(&host.nodename, 0);

    const setups = @import("infrastructure/ui/platform/x11/setup.zig");
    return setups.findCookie(file, nodename, number);
}
