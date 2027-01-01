//! The types of `wire/admin_wire`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const levels = @import("infrastructure/http/wire/admin_wire/level.zig");

/// The password of the user of the session, typed again.
pub const Password = struct {
    password: []const u8 = "",
    pub const protobuf = .{ .password = .{ 1, .string } };
};

/// How long the mode still lasts (0 is off), when it ends (`HH:MM` in the time of the server), and how long an entry
/// lasts (`dracma.admin.sudo_ms`). With it, the pause between two reloads (F5) as it is now, in seconds.
pub const Sudo = struct {
    remaining_ms: u64 = 0,
    until: []const u8 = "",
    lasts_ms: u64 = 0,
    reload_pause_s: u32 = 0,
    pub const protobuf = .{ .remaining_ms = 1, .until = .{ 2, .string }, .lasts_ms = 3, .reload_pause_s = 4 };
};

/// The pause between two reloads as an administrator typed it: the server checks it.
pub const PauseTyped = struct {
    seconds: []const u8 = "",
    pub const protobuf = .{ .seconds = .{ 1, .string } };
};

/// The pause as it was kept.
pub const Pause = struct {
    seconds: u32 = 0,
    pub const protobuf = .{ .seconds = 1 };
};

/// The CPF an administrator asks a code of Criar usuário for.
pub const CodeRequest = struct {
    login: []const u8 = "",
    pub const protobuf = .{ .login = .{ 1, .string } };
};

/// The code, shown once: the CPF as the screens show it and when the code ends (`HH:MM` of tomorrow).
pub const Code = struct {
    code: []const u8 = "",
    login: []const u8 = "",
    until: []const u8 = "",
    pub const protobuf = .{ .code = .{ 1, .string }, .login = .{ 2, .string }, .until = .{ 3, .string } };
};

/// A level on the wire.
pub const Level = enum(u32) {
    normal = 0,
    attention = 1,
    problem = 2,

    pub const of = levels.of;
    pub const level = levels.level;
};

/// The level of a line of the log: a warning (Aviso) or an error (Erro).
pub const NoticeLevel = enum(u32) {
    warning = 0,
    failure = 1,
};

/// A line of a card: what was measured, its value already written, and whether it deserves a look.
pub const Line = struct {
    label: []const u8 = "",
    value: []const u8 = "",
    level: Level = .normal,
    pub const protobuf = .{ .label = .{ 1, .string }, .value = .{ 2, .string }, .level = 3 };
};

/// A card of the screen: its title, what it is about, and its lines.
pub const Card = struct {
    title: []const u8 = "",
    note: []const u8 = "",
    lines: []const Line = &.{},
    pub const protobuf = .{ .title = .{ 1, .string }, .note = .{ 2, .string }, .lines = 3 };
};

/// A minute of Requisições por minuto, every value already written: the requests, how many ended well, in 4xx
/// (`client`) and in 5xx (`server`), and the percentiles of the time they took.
pub const Row = struct {
    time: []const u8 = "",
    total: []const u8 = "",
    ok: []const u8 = "",
    client: []const u8 = "",
    server: []const u8 = "",
    level: Level = .normal,
    p50: []const u8 = "",
    p95: []const u8 = "",
    p99: []const u8 = "",
    pub const protobuf = .{
        .time = .{ 1, .string },   .total = .{ 2, .string }, .ok = .{ 3, .string }, .client = .{ 4, .string },
        .server = .{ 5, .string }, .level = 6,               .p50 = .{ 7, .string }, .p95 = .{ 8, .string },
        .p99 = .{ 9, .string },
    };
};

/// A recent warning or error of the log: when, where it came from and what it says.
pub const Notice = struct {
    time: []const u8 = "",
    level: NoticeLevel = .warning,
    origin: []const u8 = "",
    text: []const u8 = "",
    pub const protobuf = .{ .time = .{ 1, .string }, .level = 2, .origin = .{ 3, .string }, .text = .{ 4, .string } };
};

/// The last recalculation of the totals, ready to show (`application/admin.zig`).
pub const Totals = struct {
    when: []const u8 = "",
    ledgers: []const u8 = "",
    fixed: []const u8 = "",
    duration: []const u8 = "",
    wrong: bool = false,
    pub const protobuf = .{ .when = .{ 1, .string }, .ledgers = .{ 2, .string }, .fixed = .{ 3, .string }, .duration = .{ 4, .string }, .wrong = 5 };
};

/// What a recalculation just asked did.
pub const Recount = struct {
    ledgers: u32 = 0,
    fixed: u32 = 0,
    pub const protobuf = .{ .ledgers = 1, .fixed = 2 };
};

/// The report of the screen Administração: whose health it is, when it was measured (`HH:MM:SS`), and what it shows.
/// The minutes come oldest first, the notices newest first.
pub const Health = struct {
    source: []const u8 = "",
    updated: []const u8 = "",
    cards: []const Card = &.{},
    minutes: []const Row = &.{},
    notices: []const Notice = &.{},
    /// None while none ran since the server started.
    totals: ?Totals = null,
    pub const protobuf = .{ .source = .{ 1, .string }, .updated = .{ 2, .string }, .cards = 3, .minutes = 4, .notices = 5, .totals = 6 };
};
