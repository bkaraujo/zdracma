//! The methods of `Lane`.
const std = @import("std");

const types = @import("infrastructure/ui/shell/background/types.zig");
const Lane = types.Lane;
const runners = @import("infrastructure/ui/shell/runner.zig");

// coverage: off
pub fn open(self: *Lane, init: std.process.Init, wake: runners.Wake) !*runners.Runner {
    const concurrency = @import("commons/concurrency.zig");
    self.pool = try concurrency.ThreadPool.init(init.gpa, init.io, .{ .size = 1, .queue = 64, .stack_kb = 4096 });
    const pool = &(self.pool orelse return error.NoPool);
    try pool.start();
    self.runner = .{ .gpa = init.gpa, .io = init.io, .pool = pool, .wake = wake };
    return &(self.runner orelse return error.NoRunner);
}

// coverage: off
pub fn stop(self: *Lane) void {
    if (self.pool) |*pool| pool.deinit();
    if (self.runner) |*runner| {
        runner.pool = null;
        runner.deinit();
    }
}
