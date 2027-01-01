//! The functions of `server/server_probe`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const HealthProbe = @import("application/admin.zig").HealthProbe;
const health = @import("application/admin.zig").health;
const concurrency = @import("commons/concurrency.zig");
const persistence = @import("commons/persistence.zig");
const http = @import("commons/protocol/http.zig");
const types = @import("infrastructure/http/server/server_probe/types.zig");
const ServerProbe = types.ServerProbe;

pub fn probe(self: *ServerProbe) HealthProbe {
    return .{ .context = self, .sample_fn = sample };
}

// coverage: off
pub fn sample(context: *anyopaque, scratch: Allocator) Allocator.Error!health.Sample {
    const self: *ServerProbe = @ptrCast(@alignCast(context));
    var out = try self.process.sample(scratch, .server);
    const settings = self.pool.settings;
    out.pool = poolOf(self.pool.stats(), settings.acquire_timeout_ms, settings.lease_timeout_ms);
    out.database = self.database(scratch);
    const open: u32 = if (self.connections) |found| @intCast(found.count_fn(found.context)) else 0;
    out.threads = threadsOf(self.threads.stats(), open, self.max_connections, http.fiber_stack_kb);
    const time = @import("commons/time.zig");
    const now_ms = time.clock.millis();
    const report = self.meter.report(now_ms);
    var labels: [http.report_minutes][]const u8 = undefined;
    for (&labels, report.minutes) |*label, minute| label.* = try self.process.minuteAgo(scratch, now_ms - minute.start_ms);
    out.http = try httpOf(scratch, report, labels);

    const sessions = @import("infrastructure/http/server/sessions.zig");
    const counted = self.sessions.stats(sessions.nowMs(self.sessions.io));
    out.sessions = .{ .open = counted.open, .waiting = counted.waiting, .sudo = counted.sudo };
    return out;
}

/// Measured on a free connection, given back at once; none free, not measured.
// coverage: off
pub fn database(self: *ServerProbe, scratch: Allocator) health.Database {
    const lease = (self.pool.tryAcquire() catch return .{ .unmeasured = .failed }) orelse return .{ .unmeasured = .pool_full };
    const queries = @import("infrastructure/persistence.zig").health_queries;
    const measured = queries.measure(scratch, lease.object);
    if (measured.lost) self.pool.discard(lease) else self.pool.release(lease);
    return measured.database;
}

pub fn poolOf(stats: persistence.postgresql.Pool.Stats, acquire_timeout_ms: u32, lease_timeout_ms: u32) health.Pool {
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

pub fn threadsOf(stats: concurrency.ThreadPool.Stats, connections: u32, max_connections: u32, fiber_stack_kb: u32) health.Threads {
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
pub fn httpOf(scratch: Allocator, report: http.Report, labels: [http.report_minutes][]const u8) Allocator.Error!health.Http {
    const minutes = try scratch.alloc(health.Minute, http.report_minutes);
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
