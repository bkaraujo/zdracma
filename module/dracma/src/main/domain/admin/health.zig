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

pub const Level = enum { normal, attention, problem };

/// A card of the screen: its title, what it is about, and its lines.
pub const Card = struct { title: []const u8, note: []const u8, lines: []const Line };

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
pub const NoticeLevel = enum {
    warning,
    failure,

    pub fn name(self: NoticeLevel) []const u8 {
        return switch (self) {
            .warning => "Aviso",
            .failure => "Erro",
        };
    }
};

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
};

pub const Mode = enum { server, standalone };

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

pub const Http = struct {
    minutes: []const Minute,
    /// The whole window.
    whole: Minute,
};

pub const Sessions = struct { open: u32, waiting: u32, sudo: u32 };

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
        .server => "Saúde do servidor dracma que atende este livro.",
        .standalone => "Saúde deste computador: modo standalone, sem servidor HTTP.",
    };
    const rows = if (sample.http) |http| try minutes(scratch, http.minutes) else &.{};
    return .{ .source = source, .updated = sample.now, .cards = cards.items, .minutes = rows, .notices = sample.notices };
}

fn process(scratch: Allocator, sample: Sample) !Card {
    const memory: Line = if (sample.rss_bytes) |bytes| .{ .label = "Memória (RSS)", .value = try mebibytes(scratch, bytes) } else .{
        .label = "Memória (RSS)",
        .value = "Não medida",
    };
    const lines = try scratch.dupe(Line, &.{
        .{ .label = "Versão", .value = sample.version },
        .{ .label = "Modo", .value = if (sample.mode == .server) "Servidor" else "Standalone" },
        .{ .label = "No ar há", .value = try duration(scratch, sample.uptime_ms) },
        .{ .label = "Iniciado em", .value = sample.started },
        memory,
    });
    return .{ .title = "Processo", .note = "O programa que responde.", .lines = lines };
}

fn pooled(scratch: Allocator, pool: Pool) !Card {
    const lines = try scratch.dupe(Line, &.{
        .{ .label = "Em uso", .value = try part(scratch, pool.lent, pool.max), .level = flag(pool.max > 0 and pool.lent >= pool.max, .attention) },
        .{ .label = "Livres", .value = try count(scratch, pool.idle) },
        .{ .label = "Esperando conexão", .value = try count(scratch, pool.waiting), .level = flag(pool.waiting > 0, .attention) },
        .{
            .label = try std.fmt.allocPrint(scratch, "Esperas estouradas ({d} s)", .{pool.acquire_timeout_ms / 1000}),
            .value = try count(scratch, pool.timeouts),
            .level = flag(pool.timeouts > 0, .problem),
        },
        .{
            .label = try std.fmt.allocPrint(scratch, "Presas há mais de {d} s", .{pool.lease_timeout_ms / 1000}),
            .value = try count(scratch, pool.stuck),
            .level = flag(pool.stuck > 0, .attention),
        },
    });
    return .{ .title = "Pool de conexões", .note = "Pool main: cada requisição toma uma conexão só durante a transação.", .lines = lines };
}

fn linked(scratch: Allocator, link: Link, measured: Database) !Card {
    const session: Line = if (link.open)
        .{ .label = "Conexão da sessão", .value = try std.fmt.allocPrint(scratch, "Aberta, papel {s}", .{link.login}) }
    else
        .{ .label = "Conexão da sessão", .value = "Fechada", .level = .problem };
    const lines = try scratch.dupe(Line, &.{
        session,
        .{ .label = "Trava do banco", .value = if (link.exclusive) "Exclusiva" else "Não tomada", .level = flag(!link.exclusive, .problem) },
        try roundTrip(scratch, measured),
    });
    return .{ .title = "Conexão e trava", .note = "No standalone não há pool nem servidor HTTP.", .lines = lines };
}

fn database(scratch: Allocator, measured: Database) !Card {
    var lines: std.ArrayList(Line) = .empty;
    try lines.append(scratch, try roundTrip(scratch, measured));
    try lines.append(scratch, .{ .label = "Versão", .value = orDash(measured.version) });
    const size = if (measured.size_bytes) |bytes| try mebibytes(scratch, bytes) else "—";
    try lines.append(scratch, .{ .label = "Tamanho do banco", .value = size });
    try lines.append(scratch, .{ .label = "Última migração", .value = orDash(measured.migration) });
    return .{ .title = "PostgreSQL", .note = "Medido com uma conexão livre, sem esperar por ela.", .lines = lines.items };
}

fn roundTrip(scratch: Allocator, measured: Database) !Line {
    const label = "Ida e volta (select 1)";
    const micros = measured.round_trip_us orelse return .{ .label = label, .level = .attention, .value = switch (measured.unmeasured) {
        .pool_full => "Não medido: pool cheio",
        .failed => "Não medido: o banco não respondeu",
        .closed => "Não medido: sem conexão",
    } };
    return .{ .label = label, .value = try milliseconds(scratch, micros) };
}

fn threaded(scratch: Allocator, threads: Threads) !Card {
    const lines = try scratch.dupe(Line, &.{
        .{ .label = "Threads ocupadas", .value = try std.fmt.allocPrint(scratch, "{d} de {d}", .{ threads.busy, threads.size }) },
        .{
            .label = "Fila de tarefas",
            .value = try std.fmt.allocPrint(scratch, "{d} de {d}", .{ threads.queued, threads.queue_capacity }),
            .level = flag(high(threads.queued, threads.queue_capacity), .attention),
        },
        .{
            .label = "Conexões abertas",
            .value = try part(scratch, threads.connections, threads.max_connections),
            .level = flag(high(threads.connections, threads.max_connections), .attention),
        },
        .{ .label = "Pilha das fibras", .value = try mebibytes(scratch, @as(u64, threads.connections) * threads.fiber_stack_kb * 1024) },
    });
    return .{ .title = "Threads e conexões", .note = "Esperar o banco solta a thread: cada conexão roda numa fibra.", .lines = lines };
}

fn served(scratch: Allocator, http: Http) !Card {
    const whole = http.whole;
    const per_minute = @divTrunc(@as(i64, whole.total) * 100, @as(i64, @intCast(@max(http.minutes.len, 1))));
    const lines = try scratch.dupe(Line, &.{
        .{ .label = "Requisições por minuto", .value = try decimal(scratch, per_minute) },
        .{ .label = "2xx", .value = try percent(scratch, whole.classes[1], whole.total) },
        .{ .label = "4xx", .value = try percent(scratch, whole.classes[3], whole.total) },
        .{ .label = "5xx", .value = try percent(scratch, whole.classes[4], whole.total), .level = flag(whole.classes[4] > 0, .problem) },
        try latency(scratch, "Latência p50", whole.p50_us, whole.total),
        try latency(scratch, "Latência p95", whole.p95_us, whole.total),
        try latency(scratch, "Latência p99", whole.p99_us, whole.total),
    });
    return .{ .title = "HTTP · últimos 5 min", .note = "HTTP/2 e HTTP/1.1 juntos.", .lines = lines };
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
    const bound = micros orelse return "Mais de 10.000,00 ms";
    return milliseconds(scratch, bound);
}

fn sessioned(scratch: Allocator, open: Sessions) !Card {
    const lines = try scratch.dupe(Line, &.{
        .{ .label = "Abertas", .value = try count(scratch, open.open) },
        .{ .label = "Logins esperando por senha errada", .value = try count(scratch, open.waiting) },
        .{ .label = "Em modo administrador", .value = try count(scratch, open.sudo) },
    });
    return .{ .title = "Sessões", .note = "Em memória: reiniciar o servidor fecha todas.", .lines = lines };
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

/// `3 de 10 (30,00%)`.
fn part(scratch: Allocator, used: u32, capacity: u32) ![]const u8 {
    return std.fmt.allocPrint(scratch, "{d} de {d} ({s})", .{ used, capacity, try percent(scratch, used, capacity) });
}

/// `49,50%`; `0,00%` of nothing.
pub fn percent(scratch: Allocator, part_of: u32, whole: u32) ![]const u8 {
    if (whole == 0) return "0,00%";
    const hundredths = @divTrunc(@as(i64, part_of) * 10_000 + whole / 2, whole);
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
    if (total_minutes == 0) return "menos de 1 min";
    const days = @divTrunc(total_minutes, 24 * 60);
    const hours = @divTrunc(@mod(total_minutes, 24 * 60), 60);
    const mins = @mod(total_minutes, 60);
    if (days > 0) return std.fmt.allocPrint(scratch, "{d} d {d} h {d} min", .{ days, hours, mins });
    if (hours > 0) return std.fmt.allocPrint(scratch, "{d} h {d} min", .{ hours, mins });
    return std.fmt.allocPrint(scratch, "{d} min", .{mins});
}

/// `1.240,00` from hundredths, as Portuguese writes it.
pub fn decimal(scratch: Allocator, hundredths: i64) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(scratch);
    const w = &out.writer;
    if (hundredths < 0) try w.writeByte('-');
    const magnitude = @abs(hundredths);
    var digits: [24]u8 = undefined;
    const units = digits[0..std.fmt.printInt(&digits, magnitude / 100, 10, .lower, .{})];
    for (units, 0..) |digit, index| {
        if (index > 0 and (units.len - index) % 3 == 0) try w.writeByte('.');
        try w.writeByte(digit);
    }
    try w.print(",{d:0>2}", .{magnitude % 100});
    return out.written();
}
