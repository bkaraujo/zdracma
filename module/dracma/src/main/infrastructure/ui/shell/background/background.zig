//! The functions of `shell/background`; the types name the ones that are their methods.
const std = @import("std");
const builtin = @import("builtin");

const types = @import("infrastructure/ui/shell/background/types.zig");
const Background = types.Background;
const Lane = types.Lane;
const runners = @import("infrastructure/ui/shell/runner.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.shell.background";

/// The queues; the one of reads only when `reads`, what is read having connections of its own.
// coverage: off
pub fn start(self: *Background, init: std.process.Init, reads: bool) runners.Queues {
    if (builtin.os.tag != .linux or builtin.abi.isAndroid()) return .{};

    const linux = std.os.linux;
    const made = linux.eventfd(0, linux.EFD.CLOEXEC | linux.EFD.NONBLOCK);
    if (linux.errno(made) != .SUCCESS) return .{};
    self.event = @intCast(made);
    const write = lane(self, &self.write, init) orelse return .{};
    return .{ .write = write, .read = if (reads) lane(self, &self.read, init) else null, .local = lane(self, &self.local, init) };
}

// coverage: off
fn lane(self: *Background, found: *Lane, init: std.process.Init) ?*runners.Runner {
    const logger = @import("commons/logger.zig");

    const lanes = @import("infrastructure/ui/shell/background/lane.zig");
    return lanes.open(found, init, .{ .context = self, .wake_fn = wake }) catch |err| {
        logger.warn(module_name, "a queue of calls not started: {t}", .{err});
        return null;
    };
}

// coverage: off
fn wake(context: *anyopaque) void {
    const self: *Background = @ptrCast(@alignCast(context));
    const one: u64 = 1;
    _ = std.os.linux.write(self.event, std.mem.asBytes(&one), @sizeOf(u64));
}

/// Waits for the calls already asked for, the changes first, and drops their answers.
// coverage: off
pub fn stop(self: *Background) void {
    self.write.stop();
    self.read.stop();
    self.local.stop();
    if (self.event >= 0) _ = std.os.linux.close(self.event);
}
