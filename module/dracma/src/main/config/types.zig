//! The types of `config`, with the defaults of what the file does not say. The functions are in the other files of the
//! directory; a type names the ones that are its methods.
const concurrency = @import("commons/concurrency.zig");
const persistence = @import("commons/persistence.zig");
const connection = @import("config/connection.zig");
const Limit = @import("domain/shared.zig").limit.Limit;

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

    pub const options = connection.options;
};

/// The pause between two reloads (F5) of a session (`application/access.zig`), in seconds.
pub const reload_pause = Limit.of(.{ .id = "session.reload_pause", .min = 1, .max = 60 });
/// The pause where nothing says another.
pub const default_reload_pause_s: u32 = 5;

/// The sessions of the users of the server, under `dracma.server.session`.
pub const Session = struct {
    /// A session not used for this long ends, in milliseconds.
    idle_timeout_ms: u64 = 1_800_000,
    /// Whether anyone may create a user (Criar usuário).
    signup: bool = true,
    /// Wrong passwords in a row before a login waits; each one more doubles the wait.
    max_failures: u32 = 5,
    /// Seconds between two reloads (F5) of a session, within `reload_pause`; what an administrator keeps in Administração
    /// comes before it.
    reload_pause_s: u32 = default_reload_pause_s,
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
