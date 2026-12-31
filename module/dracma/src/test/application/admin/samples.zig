//! Samples of the health for the tests: a server at ease, one with its pool full, and the standalone mode.
const health = @import("application/admin.zig").health;

pub const minutes = [_]health.Minute{
    .{ .time = "10:38", .total = 118, .classes = .{ 0, 117, 0, 1, 0 }, .p50_us = 5_000, .p95_us = 20_000, .p99_us = 50_000 },
    .{ .time = "10:39" },
    .{ .time = "10:40", .total = 3, .classes = .{ 0, 2, 0, 0, 1 }, .p50_us = 500, .p95_us = 1_000_000, .p99_us = null },
    .{ .time = "10:41", .total = 1, .classes = .{ 0, 1, 0, 0, 0 }, .p50_us = 2_000, .p95_us = 2_000, .p99_us = 2_000 },
    .{ .time = "10:42", .total = 2, .classes = .{ 1, 1, 0, 0, 0 }, .p50_us = 500, .p95_us = 500, .p99_us = 500 },
};

pub const notices = [_]health.Notice{
    .{ .time = "10:41:58", .level = .failure, .origin = "dracma.infrastructure.http.server", .text = "route failed: Broken" },
    .{ .time = "10:41:57", .level = .warning, .origin = "concurrency", .text = "pool main: 1 connection(s) lent" },
};

pub const server: health.Sample = .{
    .mode = .server,
    .version = "0.4.0-12-g6a8dad1",
    .now = "10:42:15",
    .started = "19/12/2026 06:30",
    .uptime_ms = (2 * 24 * 60 + 4 * 60 + 12) * 60_000,
    .rss_bytes = 191_260_262,
    .pool = .{ .max = 10, .idle = 5, .lent = 3, .waiting = 0, .timeouts = 0, .stuck = 0, .acquire_timeout_ms = 30_000, .lease_timeout_ms = 60_000 },
    .database = .{ .round_trip_us = 840, .version = "16.4", .size_bytes = 50_593_792, .migration = "V006 · version" },
    .threads = .{ .size = 10, .busy = 2, .queued = 0, .queue_capacity = 256, .connections = 14, .max_connections = 256, .fiber_stack_kb = 512 },
    .http = .{
        .minutes = &minutes,
        .whole = .{ .time = "", .total = 124, .classes = .{ 1, 121, 0, 1, 1 }, .p50_us = 5_000, .p95_us = 20_000, .p99_us = 50_000 },
    },
    .sessions = .{ .open = 9, .waiting = 1, .sudo = 1 },
    .notices = &notices,
};

pub const full: health.Sample = .{
    .mode = .server,
    .version = "0.4.0",
    .now = "10:42:15",
    .started = "19/12/2026 06:30",
    .uptime_ms = 3 * 60 * 60_000 + 5 * 60_000,
    .pool = .{ .max = 10, .idle = 0, .lent = 10, .waiting = 6, .timeouts = 2, .stuck = 1, .acquire_timeout_ms = 30_000, .lease_timeout_ms = 60_000 },
    .database = .{ .unmeasured = .pool_full },
    .threads = .{ .size = 10, .busy = 2, .queued = 240, .queue_capacity = 256, .connections = 240, .max_connections = 256, .fiber_stack_kb = 512 },
    .http = .{ .minutes = &minutes, .whole = .{ .time = "", .total = 10, .classes = .{ 0, 9, 0, 0, 1 }, .p50_us = 1_000_000, .p95_us = null } },
    .sessions = .{ .open = 31, .waiting = 0, .sudo = 1 },
};

pub const standalone: health.Sample = .{
    .mode = .standalone,
    .version = "0.4.0",
    .now = "10:42:15",
    .started = "21/12/2026 10:41",
    .uptime_ms = 30_000,
    .database = .{ .round_trip_us = 610, .version = "16.4" },
    .link = .{ .open = true, .login = "52998224725", .exclusive = true },
};
