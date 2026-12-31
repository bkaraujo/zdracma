//! The types of `admin/health`: what a probe measured, and what the screen shows of it. The functions are in the other
//! files of the directory; a type names the ones that are its methods.
const values = @import("application/admin/health/values.zig");
const totals = @import("application/admin/totals/types.zig");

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

    pub const name = values.name;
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
    totals: ?totals.Shown = null,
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
