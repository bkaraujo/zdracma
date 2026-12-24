//! The thread of the calls that wait on the network or the database, and the event that wakes the loop of the window
//! when one ends. On Linux; where it cannot be had, the calls are made on the thread of the window.
const std = @import("std");
const builtin = @import("builtin");

const threads = @import("commons/concurrency/thread_pool.zig");
const runners = @import("infrastructure/ui/shell/runner.zig");

const module_name: []const u8 = "dracma.infrastructure.ui.shell";

/// The thread of the calls that wait, and the event that wakes the loop of the window when one ends. Where it cannot
/// be had, the calls are made on the thread of the window.
pub const Background = struct {
    pool: ?threads.ThreadPool = null,
    runner: ?runners.Runner = null,
    event: i32 = -1,

    // coverage: off
    pub fn start(self: *Background, init: std.process.Init) ?*runners.Runner {
        if (builtin.os.tag != .linux or builtin.abi.isAndroid()) return null;

        const logger = @import("commons/logger.zig");
        return self.open(init) catch |err| {
            logger.warn(module_name, "calls stay on the thread of the window: {t}", .{err});
            return null;
        };
    }

    // coverage: off
    fn open(self: *Background, init: std.process.Init) !*runners.Runner {
        const linux = std.os.linux;
        const made = linux.eventfd(0, linux.EFD.CLOEXEC | linux.EFD.NONBLOCK);
        if (linux.errno(made) != .SUCCESS) return error.NoEvent;
        self.event = @intCast(made);
        self.pool = try threads.ThreadPool.init(init.gpa, init.io, .{ .size = 1, .queue = 64, .stack_kb = 4096 });
        const pool = &(self.pool orelse return error.NoPool);
        try pool.start();
        self.runner = .{ .gpa = init.gpa, .io = init.io, .pool = pool, .wake = .{ .context = self, .wake_fn = wake } };
        return &(self.runner orelse return error.NoRunner);
    }

    // coverage: off
    fn wake(context: *anyopaque) void {
        const self: *Background = @ptrCast(@alignCast(context));
        const one: u64 = 1;
        _ = std.os.linux.write(self.event, std.mem.asBytes(&one), @sizeOf(u64));
    }

    /// Waits for the calls already asked for, and drops their answers.
    // coverage: off
    pub fn stop(self: *Background) void {
        if (self.pool) |*pool| pool.deinit();
        if (self.runner) |*runner| {
            runner.pool = null;
            runner.deinit();
        }
        if (self.event >= 0) _ = std.os.linux.close(self.event);
    }
};
