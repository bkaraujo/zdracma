// file_length: 400
//! The health of a `dracma`, as the screen Administração shows it, after the prototype: what was measured (`Sample`)
//! becomes cards of lines, the requests by minute and the recent warnings (`Report`), ready to show. The server
//! computes it and the screen only shows it (desktop and web alike): every value with 2 decimals, percentages too
//! (49,50%), counts as integers, and a level for what deserves a look (`attention`) or is wrong (`problem`).
//!
//! What is worth a look: the pool with every connection lent, someone waiting for one or one lent for too long; the
//! database not measured; connections or the queue of tasks at 90% or more; answers of 1 s or more at p95 or p99.
//! What is wrong: waits for a connection given up, answers 5xx, the connection of the session closed.
const std = @import("std");
const Allocator = std.mem.Allocator;

const i18n = @import("commons/i18n.zig");
const messages = @import("domain/shared.zig").messages;

/// How a value is to be read: as usual, worth a look, or wrong.
pub const Level = enum { normal, attention, problem };

/// A card of the screen: its title, what it is about, and its lines.
pub const Card = struct { title: []const u8, note: []const u8, lines: []const Line };

/// A line of a card, its value already written as it is shown.
pub const Line = struct { label: []const u8, value: []const u8, level: Level = .normal };

/// A row of Requisições por minuto.
pub const Row = struct {
    time: []const u8,
    total: []const u8,
    ok: []const u8,
    client: []const u8,
    server: []const u8,
    /// The 5xx deserve a look.
    level: Level = .normal,
    p50: []const u8,
    p95: []const u8,
    p99: []const u8,
};

/// A recent warning (Aviso) or error (Erro) of the log.
pub const Notice = struct { time: []const u8, level: NoticeLevel, origin: []const u8, text: []const u8 };
/// The levels of the log the screen shows.
pub const NoticeLevel = enum {
    warning,
    failure,

    pub fn name(self: NoticeLevel) []const u8 {
        return switch (self) {
            .warning => messages.text("health.notice.warning"),
            .failure => messages.text("health.notice.failure"),
        };
    }
};

/// What the screen shows, every value already written as text.
pub const Report = struct {
    /// Whose health it is.
    source: []const u8,
    /// When it was measured, `HH:MM:SS`.
    updated: []const u8,
    cards: []const Card,
    /// Oldest first; empty in the standalone mode (no HTTP).
    minutes: []const Row,
    /// Newest first.
    notices: []const Notice,
    /// The last recalculation of the totals since the process started; null while none ran.
    totals: ?@import("domain/admin/totals.zig").Shown = null,
};

/// Which `dracma` is measured: the server, or the standalone mode, which has neither pool nor HTTP.
pub const Mode = enum { server, standalone };

/// The pool of connections of the server. `timeouts` counts the waits given up after `acquire_timeout_ms`; `stuck`, the
/// connections lent for longer than `lease_timeout_ms`.
pub const Pool = struct {
    max: u32,
    idle: u32,
    lent: u32,
    waiting: u32,
    timeouts: u32,
    stuck: u32,
    acquire_timeout_ms: u32,
    lease_timeout_ms: u32,
};

/// Why the database was not measured.
pub const Unmeasured = enum { pool_full, failed, closed };

/// What was measured of PostgreSQL; the texts are empty, and the numbers null, when it was not.
pub const Database = struct {
    /// The time of a `select 1`; null when not measured.
    round_trip_us: ?i64 = null,
    unmeasured: Unmeasured = .failed,
    version: []const u8 = "",
    size_bytes: ?u64 = null,
    migration: []const u8 = "",
};

/// The standalone mode: the connection of the session and the claim on the database.
pub const Link = struct { open: bool, login: []const u8, exclusive: bool };

/// The threads of the server, their queue of tasks, and the connections open to it, each on a fiber with its own stack.
pub const Threads = struct {
    size: u32,
    busy: u32,
    queued: u32,
    queue_capacity: u32,
    connections: u32,
    max_connections: u32,
    fiber_stack_kb: u32,
};

/// A minute of requests; the times are the upper bound of a range, in microseconds; null for none, or past the last.
pub const Minute = struct {
    time: []const u8,
    total: u32 = 0,
    classes: [5]u32 = @splat(0),
    p50_us: ?u32 = null,
    p95_us: ?u32 = null,
    p99_us: ?u32 = null,
};

/// The requests the server answered in the last minutes.
pub const Http = struct {
    minutes: []const Minute,
    /// The whole window.
    whole: Minute,
};

/// How many sessions are open, logins wait after wrong passwords, and sessions are in the administrator mode.
pub const Sessions = struct { open: u32, waiting: u32, sudo: u32 };

/// What a probe measured, which `report` makes ready to show; what the mode does not have is null.
pub const Sample = struct {
    mode: Mode,
    version: []const u8,
    /// `HH:MM:SS`.
    now: []const u8,
    /// `DD/MM/YYYY HH:MM`.
    started: []const u8,
    uptime_ms: i64,
    rss_bytes: ?u64 = null,
    pool: ?Pool = null,
    database: Database = .{},
    link: ?Link = null,
    threads: ?Threads = null,
    http: ?Http = null,
    sessions: ?Sessions = null,
    notices: []const Notice = &.{},
};

/// The report of `sample`; its texts live in `scratch`.
pub fn report(scratch: Allocator, sample: Sample) !Report {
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

fn process(scratch: Allocator, sample: Sample) !Card {
    const memory = if (sample.rss_bytes) |bytes| try mebibytes(scratch, bytes) else messages.text("health.process.memory.none");
    const mode = if (sample.mode == .server) messages.text("health.process.mode.server") else messages.text("health.process.mode.standalone");
    const lines = try scratch.dupe(Line, &.{
        .{ .label = messages.text("health.version"), .value = sample.version },
        .{ .label = messages.text("health.process.mode"), .value = mode },
        .{ .label = messages.text("health.process.uptime"), .value = try duration(scratch, sample.uptime_ms) },
        .{ .label = messages.text("health.process.started"), .value = sample.started },
        .{ .label = messages.text("health.process.memory"), .value = memory },
    });
    return .{ .title = messages.text("health.process.title"), .note = messages.text("health.process.note"), .lines = lines };
}

fn pooled(scratch: Allocator, pool: Pool) !Card {
    const acquire: i18n.Arg = .{ .name = "seconds", .value = .{ .plain = pool.acquire_timeout_ms / 1000 } };
    const lease: i18n.Arg = .{ .name = "seconds", .value = .{ .plain = pool.lease_timeout_ms / 1000 } };
    const lines = try scratch.dupe(Line, &.{
        .{
            .label = messages.text("health.pool.lent"),
            .value = try part(scratch, pool.lent, pool.max),
            .level = flag(pool.max > 0 and pool.lent >= pool.max, .attention),
        },
        .{ .label = messages.text("health.pool.idle"), .value = try count(scratch, pool.idle) },
        .{ .label = messages.text("health.pool.waiting"), .value = try count(scratch, pool.waiting), .level = flag(pool.waiting > 0, .attention) },
        .{
            .label = try messages.fill(scratch, "health.pool.timeouts", &.{acquire}),
            .value = try count(scratch, pool.timeouts),
            .level = flag(pool.timeouts > 0, .problem),
        },
        .{
            .label = try messages.fill(scratch, "health.pool.stuck", &.{lease}),
            .value = try count(scratch, pool.stuck),
            .level = flag(pool.stuck > 0, .attention),
        },
    });
    return .{ .title = messages.text("health.pool.title"), .note = messages.text("health.pool.note"), .lines = lines };
}

fn linked(scratch: Allocator, link: Link, measured: Database) !Card {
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

fn database(scratch: Allocator, measured: Database) !Card {
    var lines: std.ArrayList(Line) = .empty;
    try lines.append(scratch, try roundTrip(scratch, measured));
    try lines.append(scratch, .{ .label = messages.text("health.version"), .value = orDash(measured.version) });
    const size = if (measured.size_bytes) |bytes| try mebibytes(scratch, bytes) else "—";
    try lines.append(scratch, .{ .label = messages.text("health.database.size"), .value = size });
    try lines.append(scratch, .{ .label = messages.text("health.database.migration"), .value = orDash(measured.migration) });
    return .{ .title = "PostgreSQL", .note = messages.text("health.database.note"), .lines = lines.items };
}

fn roundTrip(scratch: Allocator, measured: Database) !Line {
    const label = messages.text("health.database.round_trip");
    const micros = measured.round_trip_us orelse return .{ .label = label, .level = .attention, .value = switch (measured.unmeasured) {
        .pool_full => messages.text("health.database.unmeasured.pool_full"),
        .failed => messages.text("health.database.unmeasured.failed"),
        .closed => messages.text("health.database.unmeasured.closed"),
    } };
    return .{ .label = label, .value = try milliseconds(scratch, micros) };
}

fn threaded(scratch: Allocator, threads: Threads) !Card {
    const lines = try scratch.dupe(Line, &.{
        .{ .label = messages.text("health.threads.busy"), .value = try of(scratch, threads.busy, threads.size) },
        .{
            .label = messages.text("health.threads.queue"),
            .value = try of(scratch, threads.queued, threads.queue_capacity),
            .level = flag(high(threads.queued, threads.queue_capacity), .attention),
        },
        .{
            .label = messages.text("health.threads.connections"),
            .value = try part(scratch, threads.connections, threads.max_connections),
            .level = flag(high(threads.connections, threads.max_connections), .attention),
        },
        .{
            .label = messages.text("health.threads.stack"),
            .value = try mebibytes(scratch, @as(u64, threads.connections) * threads.fiber_stack_kb * 1024),
        },
    });
    return .{ .title = messages.text("health.threads.title"), .note = messages.text("health.threads.note"), .lines = lines };
}

fn served(scratch: Allocator, http: Http) !Card {
    const whole = http.whole;
    const per_minute = @divTrunc(@as(i64, whole.total) * 100, @as(i64, @intCast(@max(http.minutes.len, 1))));
    const lines = try scratch.dupe(Line, &.{
        .{ .label = messages.text("health.http.per_minute"), .value = try decimal(scratch, per_minute) },
        .{ .label = "2xx", .value = try percent(scratch, whole.classes[1], whole.total) },
        .{ .label = "4xx", .value = try percent(scratch, whole.classes[3], whole.total) },
        .{ .label = "5xx", .value = try percent(scratch, whole.classes[4], whole.total), .level = flag(whole.classes[4] > 0, .problem) },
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
    return milliseconds(scratch, bound);
}

fn sessioned(scratch: Allocator, open: Sessions) !Card {
    const lines = try scratch.dupe(Line, &.{
        .{ .label = messages.text("health.sessions.open"), .value = try count(scratch, open.open) },
        .{ .label = messages.text("health.sessions.waiting"), .value = try count(scratch, open.waiting) },
        .{ .label = messages.text("health.sessions.sudo"), .value = try count(scratch, open.sudo) },
    });
    return .{ .title = messages.text("health.sessions.title"), .note = messages.text("health.sessions.note"), .lines = lines };
}

fn minutes(scratch: Allocator, list: []const Minute) ![]const Row {
    const rows = try scratch.alloc(Row, list.len);
    for (rows, list) |*row, minute| {
        const ok = minute.classes[0] + minute.classes[1] + minute.classes[2];
        row.* = .{
            .time = minute.time,
            .total = try count(scratch, minute.total),
            .ok = try count(scratch, ok),
            .client = try count(scratch, minute.classes[3]),
            .server = try count(scratch, minute.classes[4]),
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

fn orDash(text: []const u8) []const u8 {
    return if (text.len == 0) "—" else text;
}

fn count(scratch: Allocator, value: u32) ![]const u8 {
    return std.fmt.allocPrint(scratch, "{d}", .{value});
}

/// `3 de 10`.
fn of(scratch: Allocator, used: u32, capacity: u32) ![]const u8 {
    return messages.fill(scratch, "health.of", &.{
        .{ .name = "used", .value = .{ .plain = used } },
        .{ .name = "capacity", .value = .{ .plain = capacity } },
    });
}

/// `3 de 10 (30,00%)`.
fn part(scratch: Allocator, used: u32, capacity: u32) ![]const u8 {
    return messages.fill(scratch, "health.share", &.{
        .{ .name = "used", .value = .{ .plain = used } },
        .{ .name = "capacity", .value = .{ .plain = capacity } },
        .{ .name = "percent", .value = .{ .text = try percent(scratch, used, capacity) } },
    });
}

/// `49,50%`; `0,00%` of nothing.
pub fn percent(scratch: Allocator, part_of: u32, whole: u32) ![]const u8 {
    const hundredths = if (whole == 0) 0 else @divTrunc(@as(i64, part_of) * 10_000 + whole / 2, whole);
    return std.fmt.allocPrint(scratch, "{s}%", .{try decimal(scratch, hundredths)});
}

/// `0,84 ms` from microseconds.
pub fn milliseconds(scratch: Allocator, micros: i64) ![]const u8 {
    return std.fmt.allocPrint(scratch, "{s} ms", .{try decimal(scratch, @divTrunc(micros + 5, 10))});
}

/// `182,40 MiB` from bytes.
pub fn mebibytes(scratch: Allocator, bytes: u64) ![]const u8 {
    const hundredths: i64 = @intCast(@min((bytes * 100 + (1 << 19)) >> 20, std.math.maxInt(i64)));
    return std.fmt.allocPrint(scratch, "{s} MiB", .{try decimal(scratch, hundredths)});
}

/// `2 d 4 h 12 min`; under a minute, `menos de 1 min`.
pub fn duration(scratch: Allocator, ms: i64) ![]const u8 {
    const total_minutes = @divTrunc(@max(ms, 0), std.time.ms_per_min);
    if (total_minutes == 0) return messages.text("health.duration.short");
    const days = @divTrunc(total_minutes, 24 * 60);
    const hours = @divTrunc(@mod(total_minutes, 24 * 60), 60);
    const mins = @mod(total_minutes, 60);
    const args = [_]i18n.Arg{
        .{ .name = "days", .value = .{ .plain = @intCast(@min(days, std.math.maxInt(u32))) } },
        .{ .name = "hours", .value = .{ .plain = @intCast(hours) } },
        .{ .name = "minutes", .value = .{ .plain = @intCast(mins) } },
    };
    if (days > 0) return messages.fill(scratch, "health.duration.days", &args);
    if (hours > 0) return messages.fill(scratch, "health.duration.hours", &args);
    return messages.fill(scratch, "health.duration.minutes", &args);
}

/// `1.240,00` from hundredths, with the separators of the language.
pub fn decimal(scratch: Allocator, hundredths: i64) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(scratch);
    if (hundredths < 0) try out.writer.writeByte('-');
    try i18n.format.amount(&out.writer, messages.portuguese, @abs(hundredths));
    return out.written();
}
