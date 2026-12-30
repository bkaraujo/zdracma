//! What the server reads of `application.yaml`, under `dracma.server`: `threads`, `http`, `persistence.database` and
//! `persistence.pool`, `session`, `web`; under `dracma.client`, the server the client mode calls; and, under
//! `dracma.admin`, who may enter the administrator mode and for how long. What is absent keeps the default; unknown keys
//! are ignored, and the ones of `http` that are no longer used are warned about.
const std = @import("std");

const concurrency = @import("commons/concurrency.zig");
const persistence = @import("commons/persistence.zig");
const serializer = @import("commons/serializer.zig");
const reload = @import("domain/access/reload.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.config";

/// Where the server listens and how long it waits for a client, under `dracma.server.http`.
pub const Http = struct {
    /// The IP listened on, as a literal: loopback by default; `0.0.0.0` (or `::`) takes every interface, as in the
    /// Docker image (`build/docker/`).
    address: []const u8 = "127.0.0.1",
    port: u16 = 8080,
    /// Connections open at once; more wait in the system's queue until one closes.
    max_connections: u16 = 256,
    /// A connection silent between requests for this long is closed; 0 is no limit.
    keep_alive_timeout_ms: u32 = 30_000,
    /// Longest wait for the rest of a request, or for the client to take the response; 0 is no limit.
    request_timeout_ms: u32 = 30_000,
    /// Longest a request may take to arrive as a whole, plus 1 ms for every 8 bytes of it; 0 is no limit.
    arrival_timeout_ms: u32 = 60_000,
};

/// The keys of `http` from when it had threads of its own; the shared ones are under `threads`.
const retired_http = [_][]const u8{ "min_idle", "max_size", "queue_size", "idle_timeout_ms" };

/// Without the password, which never goes in the file.
pub const Database = struct {
    host: []const u8 = "localhost",
    port: u16 = 5432,
    database: []const u8 = "dracma",
    user: []const u8 = "dracma",
    /// Longest wait for the server to take a connection, and for each answer until the session is open; also for an idle
    /// connection to prove it still works. 0 is no limit.
    connect_timeout_ms: u32 = (persistence.Timeouts{}).connect_ms,
    /// The server cancels a statement that runs, or waits for a lock, longer than this; 0 is no limit. The migrations and
    /// the import of the Java data have none.
    statement_timeout_ms: u32 = (persistence.Timeouts{}).statement_ms,
    /// A server silent for this long while it owes an answer is gone, and the connection is dropped; 0 is no limit. Above
    /// `statement_timeout_ms`, or it ends the statement first.
    response_timeout_ms: u32 = (persistence.Timeouts{}).response_ms,

    pub fn options(self: Database, password: []const u8) persistence.postgresql.Options {
        return .{
            .host = self.host,
            .port = self.port,
            .database = self.database,
            .user = self.user,
            .password = password,
            .timeouts = .{
                .connect_ms = self.connect_timeout_ms,
                .statement_ms = self.statement_timeout_ms,
                .response_ms = self.response_timeout_ms,
            },
        };
    }
};

/// The sessions of the users of the server, under `dracma.server.session`.
pub const Session = struct {
    /// A session not used for this long ends, in milliseconds.
    idle_timeout_ms: u64 = 1_800_000,
    /// Whether anyone may create a user (Criar usuário).
    signup: bool = true,
    /// Wrong passwords in a row before a login waits; each one more doubles the wait.
    max_failures: u32 = 5,
    /// Seconds between two reloads (F5) of a session (`domain/access/reload.zig`); what an administrator keeps in
    /// Administração comes before it.
    reload_pause_s: u32 = reload.default_s,
};

/// The web client the server hands to the browser, under `dracma.server.web`.
pub const Web = struct {
    /// Development: the folder whose files are served in place of the ones built into the binary (`module/dracma/src/web`),
    /// read again on each request; empty, the ones built in.
    directory: []const u8 = "",
};

/// What the client mode reads, under `dracma.client`.
pub const Client = struct {
    /// The server, as `http://host:port`; empty, the client keeps the book of this device. Only http: the TLS, where
    /// there is one, is the reverse proxy's in front of the server.
    api: []const u8 = "",
    /// Longest wait for each read and write of a call; 0 is no limit. Above what the server may take to answer (its
    /// `response_timeout_ms`), so that the client does not give up on a change the server is still making.
    timeout_ms: u32 = 45_000,
    /// Longest wait to connect to the server; 0 is no limit.
    connect_timeout_ms: u32 = 10_000,
};

/// The administrator mode, under `dracma.admin`, read by the server and the standalone mode.
pub const Admin = struct {
    /// The CPFs (with their dots and dash or without them) that may enter the administrator mode (Administração); no one
    /// by default.
    cpfs: []const []const u8 = &.{},
    /// The password of the initial administrator (login 000.000.000-00) of the server mode; empty or absent, it is
    /// blocked.
    password: []const u8 = "",
    /// How long the mode lasts once the password is typed again, in milliseconds; never renewed by use.
    sudo_ms: u64 = 900_000,
};

/// Where the server is.
pub const Endpoint = struct { host: []const u8, port: u16 };

/// The host and the port of `api` (`http://host[:port][/]`; 80 without a port); `InvalidSetting` for any other. An IPv6
/// address goes between brackets (`http://[::1]:5000`), which the host answered does not have.
pub fn endpoint(api: []const u8) Error!Endpoint {
    const scheme = "http://";
    if (!std.ascii.startsWithIgnoreCase(api, scheme)) return error.InvalidSetting;
    const rest = std.mem.trimEnd(u8, api[scheme.len..], "/");
    if (std.mem.findScalar(u8, rest, '/') != null) return error.InvalidSetting;
    if (std.mem.startsWith(u8, rest, "[")) {
        const close = std.mem.findScalar(u8, rest, ']') orelse return error.InvalidSetting;
        _ = std.Io.net.Ip6Address.parse(rest[1..close], 0) catch return error.InvalidSetting;
        const after = rest[close + 1 ..];
        if (after.len == 0) return .{ .host = rest[1..close], .port = 80 };
        if (after[0] != ':') return error.InvalidSetting;
        return .{ .host = rest[1..close], .port = try portOf(after[1..]) };
    }
    const colon = std.mem.findScalar(u8, rest, ':') orelse return .{ .host = try host(rest), .port = 80 };
    return .{ .host = try host(rest[0..colon]), .port = try portOf(rest[colon + 1 ..]) };
}

fn portOf(text: []const u8) Error!u16 {
    const port = std.fmt.parseInt(u16, text, 10) catch return error.InvalidSetting;
    return if (port == 0) error.InvalidSetting else port;
}

fn host(text: []const u8) Error![]const u8 {
    if (text.len == 0 or std.mem.findAny(u8, text, " \t@?#") != null) return error.InvalidSetting;
    return text;
}

/// All that is read of the file; the defaults are what is used where it says nothing.
pub const Config = struct {
    admin: Admin = .{},
    client: Client = .{},
    session: Session = .{},
    database: Database = .{},
    pool: concurrency.PoolSettings = .{ .acquire_timeout_ms = 10_000 },
    threads: concurrency.ThreadPoolOptions = .{},
    http: Http = .{},
    web: Web = .{},
};

/// A setting of another type or out of its range, or a `dracma.client.api` that is no `http` address.
pub const Error = error{InvalidSetting};

/// The configuration of `text`; its strings live in `arena`.
pub fn parse(arena: std.mem.Allocator, text: []const u8) !Config {
    var out: Config = .{};

    const yaml = @import("commons/lang/yaml.zig");
    const document = try yaml.parse(arena, text) orelse return out;
    const root = document.get("dracma") orelse serializer.Value.null;
    const server = root.get("server") orelse serializer.Value.null;
    try fill(arena, Admin, &out.admin, root.get("admin"));
    try fill(arena, Client, &out.client, root.get("client"));
    const stored = server.get("persistence") orelse serializer.Value.null;
    try fill(arena, Database, &out.database, stored.get("database"));
    try fill(arena, concurrency.PoolSettings, &out.pool, stored.get("pool"));
    try fill(arena, concurrency.ThreadPoolOptions, &out.threads, server.get("threads"));
    try fill(arena, Http, &out.http, server.get("http"));
    try fill(arena, Session, &out.session, server.get("session"));
    if (!reload.pause.holds(out.session.reload_pause_s)) return error.InvalidSetting;
    try fill(arena, Web, &out.web, server.get("web"));
    warnRetired(server.get("http"));
    return out;
}

fn warnRetired(section: ?serializer.Value) void {
    const found = section orelse return;
    const logger = @import("commons/logger.zig");
    for (retired_http) |name| {
        if (found.get(name) != null) logger.warn(module_name, "dracma.server.http.{s} is no longer used; see dracma.server.threads", .{name});
    }
}

fn fill(arena: std.mem.Allocator, comptime T: type, into: *T, section: ?serializer.Value) (Error || std.mem.Allocator.Error)!void {
    const found = section orelse return;
    const info = @typeInfo(T).@"struct";
    inline for (info.field_names, info.field_types) |name, Field| {
        if (found.get(name)) |value| @field(into, name) = try convert(arena, Field, value);
    }
}

fn convert(arena: std.mem.Allocator, comptime T: type, value: serializer.Value) (Error || std.mem.Allocator.Error)!T {
    switch (T) {
        []const []const u8 => {
            if (value != .list) return error.InvalidSetting;
            const texts = try arena.alloc([]const u8, value.list.len);
            for (texts, value.list) |*text, item| text.* = if (item == .string) item.string else return error.InvalidSetting;
            return texts;
        },
        bool => return if (value == .boolean) value.boolean else error.InvalidSetting,
        []const u8 => return if (value == .string) value.string else error.InvalidSetting,
        else => {
            if (value != .int) return error.InvalidSetting;
            return std.math.cast(T, value.int) orelse error.InvalidSetting;
        },
    }
}
