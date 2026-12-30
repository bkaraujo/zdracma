//! The threads of the calls that wait, one for each queue of `runner.Queues`, and the event that wakes the loop of the
//! window when one of them ends. On Linux; where it cannot be had, the calls are made on the thread of the window.
const std = @import("std");
const builtin = @import("builtin");

const concurrency = @import("commons/concurrency.zig");
const runners = @import("infrastructure/ui/shell/runner.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.shell";

/// The thread of one queue.
const Lane = struct {
    pool: ?concurrency.ThreadPool = null,
    runner: ?runners.Runner = null,

    // coverage: off
    fn open(self: *Lane, init: std.process.Init, wake: runners.Wake) !*runners.Runner {
        self.pool = try concurrency.ThreadPool.init(init.gpa, init.io, .{ .size = 1, .queue = 64, .stack_kb = 4096 });
        const pool = &(self.pool orelse return error.NoPool);
        try pool.start();
        self.runner = .{ .gpa = init.gpa, .io = init.io, .pool = pool, .wake = wake };
        return &(self.runner orelse return error.NoRunner);
    }

    // coverage: off
    fn stop(self: *Lane) void {
        if (self.pool) |*pool| pool.deinit();
        if (self.runner) |*runner| {
            runner.pool = null;
            runner.deinit();
        }
    }
};

/// The threads of the calls that wait, and the event that wakes the loop of the window when one ends. Where one cannot
/// be had, its calls are made as those of the changes, or on the thread of the window.
pub const Background = struct {
    write: Lane = .{},
    read: Lane = .{},
    local: Lane = .{},
    event: i32 = -1,

    /// The queues; the one of reads only when `reads`, what is read having connections of its own.
    // coverage: off
    pub fn start(self: *Background, init: std.process.Init, reads: bool) runners.Queues {
        if (builtin.os.tag != .linux or builtin.abi.isAndroid()) return .{};

        const linux = std.os.linux;
        const made = linux.eventfd(0, linux.EFD.CLOEXEC | linux.EFD.NONBLOCK);
        if (linux.errno(made) != .SUCCESS) return .{};
        self.event = @intCast(made);
        const write = self.lane(&self.write, init) orelse return .{};
        return .{ .write = write, .read = if (reads) self.lane(&self.read, init) else null, .local = self.lane(&self.local, init) };
    }

    // coverage: off
    fn lane(self: *Background, found: *Lane, init: std.process.Init) ?*runners.Runner {
        const logger = @import("commons/logger.zig");
        return found.open(init, .{ .context = self, .wake_fn = wake }) catch |err| {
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
};
