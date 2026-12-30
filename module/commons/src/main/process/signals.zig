//! SIGINT and SIGTERM read as data, so that Ctrl+C or a `kill` ends the program in order, its resources closed and
//! logged. `block` must come before any thread starts, so that every thread inherits the blocked signals; from then on
//! `handle` becomes readable once one arrives, for a loop that also waits on other things, and `wait` waits for one.
//! `unblock` gives them back their usual effect. Linux only.
const std = @import("std");
const linux = std.os.linux;

const logger = @import("logger.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.process";

/// The system did not block the signals or open their descriptor.
pub const Error = error{SystemResources};

/// Set by `block` before any thread starts, cleared by `unblock` after they ended: never raced.
var descriptor: linux.fd_t = -1;
/// The signal mask `block` replaced, which `unblock` puts back; only set while `descriptor` is open.
var previous: linux.sigset_t = undefined;

fn stopping() linux.sigset_t {
    var set = linux.sigemptyset();
    linux.sigaddset(&set, .INT);
    linux.sigaddset(&set, .TERM);
    return set;
}

pub fn block() Error!void {
    logger.trace(module_name, "blocking SIGINT and SIGTERM", .{});
    descriptor = try open();
}

pub fn unblock() void {
    if (descriptor < 0) return;
    logger.trace(module_name, "unblocking SIGINT and SIGTERM", .{});
    _ = linux.close(descriptor);
    descriptor = -1;
    _ = linux.sigprocmask(linux.SIG.SETMASK, &previous, null);
}

/// Readable once SIGINT or SIGTERM has arrived; -1 when they are not blocked.
pub fn handle() linux.fd_t {
    return descriptor;
}

/// Waits for SIGINT or SIGTERM and gives its name.
pub fn wait() []const u8 {
    return if (receive() == @backingInt(linux.SIG.INT)) "SIGINT" else "SIGTERM";
}

/// The number of the next signal, once it arrives.
// coverage: off
fn receive() u32 {
    var info: linux.signalfd_siginfo = undefined;
    while (true) {
        var fds = [_]linux.pollfd{.{ .fd = descriptor, .events = linux.POLL.IN, .revents = 0 }};
        _ = linux.poll(&fds, fds.len, -1);
        const result = linux.read(descriptor, std.mem.asBytes(&info), @sizeOf(linux.signalfd_siginfo));
        if (linux.errno(result) == .SUCCESS) return info.signo;
    }
}

/// Blocks the two signals, keeping the mask they replace in `previous`, and opens the descriptor that reads them.
// coverage: off
fn open() Error!linux.fd_t {
    const set = stopping();
    if (linux.errno(linux.sigprocmask(linux.SIG.BLOCK, &set, &previous)) != .SUCCESS) return error.SystemResources;
    const result = linux.signalfd(-1, &set, linux.SFD.CLOEXEC | linux.SFD.NONBLOCK);
    if (linux.errno(result) == .SUCCESS) return @intCast(result);
    _ = linux.sigprocmask(linux.SIG.SETMASK, &previous, null);
    return error.SystemResources;
}
