//! The thread that looks after a `Pool`: every `maintenance_interval_ms` it closes expired connections, refills
//! `min_idle` and reports the ones lent for too long.
const module_name: []const u8 = "persistence.pooling";
const logger = @import("logger.zig");

const std = @import("std");
const pool_module = @import("persistence/pooling/pool.zig");

const Pool = pool_module.Pool;

/// A keeper must not move once started, and is stopped before its pool is freed.
pub const Keeper = struct {
    pool: *Pool,
    io: std.Io,
    stopping: std.Io.Event = .unset,
    group: std.Io.Group = .init,

    pub fn init(pool: *Pool, io: std.Io) Keeper {
        return .{ .pool = pool, .io = io };
    }

    pub fn start(self: *Keeper) std.Io.ConcurrentError!void {
        logger.trace(module_name, "keeper starting", .{});
        try self.group.concurrent(self.io, run, .{self});
    }

    pub fn stop(self: *Keeper) void {
        logger.trace(module_name, "keeper stopping", .{});
        self.stopping.set(self.io);
        self.group.cancel(self.io);
    }

    fn run(self: *Keeper) void {
        const interval: std.Io.Timeout = .{ .duration = .{
            .raw = .fromMilliseconds(self.pool.settings.maintenance_interval_ms),
            .clock = .awake,
        } };
        while (!self.stopping.isSet()) {
            self.pool.maintain();
            _ = self.pool.checkLeases();
            self.stopping.waitTimeout(self.io, interval) catch {};
        }
    }
};
