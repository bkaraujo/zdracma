//! Makes the report of what was measured: a card for each part of the process, and the rows of the requests by minute.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("application/admin/health/types.zig");
const Card = types.Card;
const Level = types.Level;
const Line = types.Line;
const values = @import("application/admin/health/values.zig");
const i18n = @import("commons/i18n.zig");
const messages = @import("domain/shared.zig").messages;

/// The report of `sample`; its texts live in `scratch`.
pub fn report(scratch: Allocator, sample: types.Sample) !types.Report {
    var cards: std.ArrayList(Card) = .empty;
    try cards.append(scratch, try process(scratch, sample));
    if (sample.pool) |pool| try cards.append(scratch, try pooled(scratch, pool));
    if (sample.link) |link| try cards.append(scratch, try linked(scratch, link, sample.database));
    try cards.append(scratch, try database(scratch, sample.database));
    if (sample.threads) |threads| try cards.append(scratch, try threaded(scratch, threads));
    if (sample.http) |http| try cards.append(scratch, try served(scratch, http));
    if (sample.sessions) |open| try cards.append(scratch, try sessioned(scratch, open));
    const source = switch (sample.mode) {
        .server => messages.text("health.source.server"),
        .standalone => messages.text("health.source.standalone"),
    };
    const rows = if (sample.http) |http| try minutes(scratch, http.minutes) else &.{};
    return .{ .source = source, .updated = sample.now, .cards = cards.items, .minutes = rows, .notices = sample.notices };
}

fn process(scratch: Allocator, sample: types.Sample) !Card {
    const memory = if (sample.rss_bytes) |bytes| try values.mebibytes(scratch, bytes) else messages.text("health.process.memory.none");
    const mode = if (sample.mode == .server) messages.text("health.process.mode.server") else messages.text("health.process.mode.standalone");
    const lines = try scratch.dupe(Line, &.{
        .{ .label = messages.text("health.version"), .value = sample.version },
        .{ .label = messages.text("health.process.mode"), .value = mode },
        .{ .label = messages.text("health.process.uptime"), .value = try values.duration(scratch, sample.uptime_ms) },
        .{ .label = messages.text("health.process.started"), .value = sample.started },
        .{ .label = messages.text("health.process.memory"), .value = memory },
    });
    return .{ .title = messages.text("health.process.title"), .note = messages.text("health.process.note"), .lines = lines };
}

fn pooled(scratch: Allocator, pool: types.Pool) !Card {
    const acquire: i18n.Arg = .{ .name = "seconds", .value = .{ .plain = pool.acquire_timeout_ms / 1000 } };
    const lease: i18n.Arg = .{ .name = "seconds", .value = .{ .plain = pool.lease_timeout_ms / 1000 } };
    const lines = try scratch.dupe(Line, &.{
        .{
            .label = messages.text("health.pool.lent"),
            .value = try values.part(scratch, pool.lent, pool.max),
            .level = flag(pool.max > 0 and pool.lent >= pool.max, .attention),
        },
        .{ .label = messages.text("health.pool.idle"), .value = try values.count(scratch, pool.idle) },
        .{
            .label = messages.text("health.pool.waiting"),
            .value = try values.count(scratch, pool.waiting),
            .level = flag(pool.waiting > 0, .attention),
        },
        .{
            .label = try messages.fill(scratch, "health.pool.timeouts", &.{acquire}),
            .value = try values.count(scratch, pool.timeouts),
            .level = flag(pool.timeouts > 0, .problem),
        },
        .{
            .label = try messages.fill(scratch, "health.pool.stuck", &.{lease}),
            .value = try values.count(scratch, pool.stuck),
            .level = flag(pool.stuck > 0, .attention),
        },
    });
    return .{ .title = messages.text("health.pool.title"), .note = messages.text("health.pool.note"), .lines = lines };
}

fn linked(scratch: Allocator, link: types.Link, measured: types.Database) !Card {
    const role: i18n.Arg = .{ .name = "role", .value = .{ .text = link.login } };
    const session: Line = if (link.open)
        .{ .label = messages.text("health.link.session"), .value = try messages.fill(scratch, "health.link.open", &.{role}) }
    else
        .{ .label = messages.text("health.link.session"), .value = messages.text("health.link.closed"), .level = .problem };
    const claim = if (link.exclusive) messages.text("health.link.claim.exclusive") else messages.text("health.link.claim.none");
    const lines = try scratch.dupe(Line, &.{
        session,
        .{ .label = messages.text("health.link.claim"), .value = claim, .level = flag(!link.exclusive, .problem) },
        try roundTrip(scratch, measured),
    });
    return .{ .title = messages.text("health.link.title"), .note = messages.text("health.link.note"), .lines = lines };
}

fn database(scratch: Allocator, measured: types.Database) !Card {
    var lines: std.ArrayList(Line) = .empty;
    try lines.append(scratch, try roundTrip(scratch, measured));
    try lines.append(scratch, .{ .label = messages.text("health.version"), .value = values.orDash(measured.version) });
    const size = if (measured.size_bytes) |bytes| try values.mebibytes(scratch, bytes) else "—";
    try lines.append(scratch, .{ .label = messages.text("health.database.size"), .value = size });
    try lines.append(scratch, .{ .label = messages.text("health.database.migration"), .value = values.orDash(measured.migration) });
    return .{ .title = "PostgreSQL", .note = messages.text("health.database.note"), .lines = lines.items };
}

fn roundTrip(scratch: Allocator, measured: types.Database) !Line {
    const label = messages.text("health.database.round_trip");
    const micros = measured.round_trip_us orelse return .{ .label = label, .level = .attention, .value = switch (measured.unmeasured) {
        .pool_full => messages.text("health.database.unmeasured.pool_full"),
        .failed => messages.text("health.database.unmeasured.failed"),
        .closed => messages.text("health.database.unmeasured.closed"),
    } };
    return .{ .label = label, .value = try values.milliseconds(scratch, micros) };
}

fn threaded(scratch: Allocator, threads: types.Threads) !Card {
    const lines = try scratch.dupe(Line, &.{
        .{ .label = messages.text("health.threads.busy"), .value = try values.of(scratch, threads.busy, threads.size) },
        .{
            .label = messages.text("health.threads.queue"),
            .value = try values.of(scratch, threads.queued, threads.queue_capacity),
            .level = flag(high(threads.queued, threads.queue_capacity), .attention),
        },
        .{
            .label = messages.text("health.threads.connections"),
            .value = try values.part(scratch, threads.connections, threads.max_connections),
            .level = flag(high(threads.connections, threads.max_connections), .attention),
        },
        .{
            .label = messages.text("health.threads.stack"),
            .value = try values.mebibytes(scratch, @as(u64, threads.connections) * threads.fiber_stack_kb * 1024),
        },
    });
    return .{ .title = messages.text("health.threads.title"), .note = messages.text("health.threads.note"), .lines = lines };
}

fn served(scratch: Allocator, http: types.Http) !Card {
    const whole = http.whole;
    const per_minute = @divTrunc(@as(i64, whole.total) * 100, @as(i64, @intCast(@max(http.minutes.len, 1))));
    const lines = try scratch.dupe(Line, &.{
        .{ .label = messages.text("health.http.per_minute"), .value = try values.decimal(scratch, per_minute) },
        .{ .label = "2xx", .value = try values.percent(scratch, whole.classes[1], whole.total) },
        .{ .label = "4xx", .value = try values.percent(scratch, whole.classes[3], whole.total) },
        .{ .label = "5xx", .value = try values.percent(scratch, whole.classes[4], whole.total), .level = flag(whole.classes[4] > 0, .problem) },
        try latency(scratch, messages.text("health.http.p50"), whole.p50_us, whole.total),
        try latency(scratch, messages.text("health.http.p95"), whole.p95_us, whole.total),
        try latency(scratch, messages.text("health.http.p99"), whole.p99_us, whole.total),
    });
    return .{ .title = messages.text("health.http.title"), .note = messages.text("health.http.note"), .lines = lines };
}

/// Answers from 1 s on deserve a look.
const slow_us = 1_000_000;

fn latency(scratch: Allocator, label: []const u8, micros: ?u32, total: u32) !Line {
    const value = try shareText(scratch, micros, total);
    const slow = total > 0 and (micros orelse slow_us) >= slow_us;
    return .{ .label = label, .value = value, .level = flag(slow, .attention) };
}

/// A share of the time: up to its bound in ms; past the last bound, more than it; `—` without requests.
fn shareText(scratch: Allocator, micros: ?u32, total: u32) ![]const u8 {
    if (total == 0) return "—";
    const bound = micros orelse return messages.text("health.http.over");
    return values.milliseconds(scratch, bound);
}

fn sessioned(scratch: Allocator, open: types.Sessions) !Card {
    const lines = try scratch.dupe(Line, &.{
        .{ .label = messages.text("health.sessions.open"), .value = try values.count(scratch, open.open) },
        .{ .label = messages.text("health.sessions.waiting"), .value = try values.count(scratch, open.waiting) },
        .{ .label = messages.text("health.sessions.sudo"), .value = try values.count(scratch, open.sudo) },
    });
    return .{ .title = messages.text("health.sessions.title"), .note = messages.text("health.sessions.note"), .lines = lines };
}

fn minutes(scratch: Allocator, list: []const types.Minute) ![]const types.Row {
    const rows = try scratch.alloc(types.Row, list.len);
    for (rows, list) |*row, minute| {
        const ok = minute.classes[0] + minute.classes[1] + minute.classes[2];
        row.* = .{
            .time = minute.time,
            .total = try values.count(scratch, minute.total),
            .ok = try values.count(scratch, ok),
            .client = try values.count(scratch, minute.classes[3]),
            .server = try values.count(scratch, minute.classes[4]),
            .level = flag(minute.classes[4] > 0, .problem),
            .p50 = try shareText(scratch, minute.p50_us, minute.total),
            .p95 = try shareText(scratch, minute.p95_us, minute.total),
            .p99 = try shareText(scratch, minute.p99_us, minute.total),
        };
    }
    return rows;
}

fn flag(on: bool, level: Level) Level {
    return if (on) level else .normal;
}

/// At 90% or more of `capacity`.
fn high(used: u32, capacity: u32) bool {
    return capacity > 0 and @as(u64, used) * 10 >= @as(u64, capacity) * 9;
}
