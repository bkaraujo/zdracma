//! The health of the server, for the screen Administração: the process, the pool of connections, PostgreSQL measured on
//! a connection of the pool that is free now (none free, it is not measured: the screen never waits for the pool it
//! watches), the threads and the connections of HTTP, the requests of the last minutes (`commons/protocol/http/meter.zig`)
//! and the sessions.
const std = @import("std");
const Allocator = std.mem.Allocator;

const HealthProbe = @import("application/ports/health_probe.zig").HealthProbe;
const thread_pool = @import("commons/concurrency/thread_pool.zig");
const meters = @import("commons/protocol/http/meter.zig");
const health = @import("domain/admin/health.zig");
const Process = @import("infrastructure/health/process.zig").Process;
const backends = @import("infrastructure/http/server/backend.zig");
const sessions = @import("infrastructure/http/server/sessions.zig");

/// What the probe watches, all of it borrowed from the server; `max_connections` is the limit of HTTP, not of the pool.
pub const ServerProbe = struct {
    process: *const Process,
    pool: *backends.Postgres.Pool,
    threads: *thread_pool.ThreadPool,
    meter: *const meters.Meter,
    sessions: *sessions.Sessions,
    max_connections: u32,
    /// The connections of HTTP open now; null until the server starts.
    connections: ?Connections = null,

    /// How many connections the HTTP server has open, asked of it at each sample.
    pub const Connections = struct {
        context: *const anyopaque,
        count_fn: *const fn (*const anyopaque) usize,
    };

    pub fn probe(self: *ServerProbe) HealthProbe {
        return .{ .context = self, .sample_fn = sample };
    }

    // coverage: off
    fn sample(context: *anyopaque, scratch: Allocator) Allocator.Error!health.Sample {
        const self: *ServerProbe = @ptrCast(@alignCast(context));
        var out = try self.process.sample(scratch, .server);
        const settings = self.pool.settings;
        out.pool = poolOf(self.pool.stats(), settings.acquire_timeout_ms, settings.lease_timeout_ms);
        out.database = self.database(scratch);
        const open: u32 = if (self.connections) |found| @intCast(found.count_fn(found.context)) else 0;
        const http_server = @import("commons/protocol/http/server.zig");
        out.threads = threadsOf(self.threads.stats(), open, self.max_connections, http_server.fiber_stack_kb);
        const clock = @import("commons/clock.zig");
        const now_ms = clock.millis();
        const report = self.meter.report(now_ms);
        var labels: [meters.window][]const u8 = undefined;
        for (&labels, report.minutes) |*label, minute| label.* = try self.process.minuteAgo(scratch, now_ms - minute.start_ms);
        out.http = try httpOf(scratch, report, labels);
        const counted = self.sessions.stats(sessions.nowMs(self.sessions.io));
        out.sessions = .{ .open = counted.open, .waiting = counted.waiting, .sudo = counted.sudo };
        return out;
    }

    /// Measured on a free connection, given back at once; none free, not measured.
    // coverage: off
    fn database(self: *ServerProbe, scratch: Allocator) health.Database {
        const lease = (self.pool.tryAcquire() catch return .{ .unmeasured = .failed }) orelse return .{ .unmeasured = .pool_full };
        const queries = @import("infrastructure/persistence/health_queries.zig");
        const measured = queries.measure(scratch, lease.object);
        if (measured.lost) self.pool.discard(lease) else self.pool.release(lease);
        return measured.database;
    }
};

pub fn poolOf(stats: backends.Postgres.Pool.Stats, acquire_timeout_ms: u32, lease_timeout_ms: u32) health.Pool {
    return .{
        .max = stats.max,
        .idle = stats.idle,
        .lent = stats.lent,
        .waiting = stats.waiting,
        .timeouts = stats.timeouts,
        .stuck = stats.stuck,
        .acquire_timeout_ms = acquire_timeout_ms,
        .lease_timeout_ms = lease_timeout_ms,
    };
}

pub fn threadsOf(stats: thread_pool.ThreadPool.Stats, connections: u32, max_connections: u32, fiber_stack_kb: u32) health.Threads {
    return .{
        .size = stats.threads,
        .busy = stats.busy,
        .queued = stats.queued,
        .queue_capacity = stats.queue_capacity,
        .connections = connections,
        .max_connections = max_connections,
        .fiber_stack_kb = fiber_stack_kb,
    };
}

/// The report of the meter, each minute with its time of day in `labels`.
pub fn httpOf(scratch: Allocator, report: meters.Report, labels: [meters.window][]const u8) Allocator.Error!health.Http {
    const minutes = try scratch.alloc(health.Minute, meters.window);
    for (minutes, report.minutes, labels) |*minute, given, label| minute.* = .{
        .time = label,
        .total = given.total,
        .classes = given.classes,
        .p50_us = given.p50_us,
        .p95_us = given.p95_us,
        .p99_us = given.p99_us,
    };
    const whole: health.Minute = .{
        .time = "",
        .total = report.total,
        .classes = report.classes,
        .p50_us = report.p50_us,
        .p95_us = report.p95_us,
        .p99_us = report.p99_us,
    };
    return .{ .minutes = minutes, .whole = whole };
}
