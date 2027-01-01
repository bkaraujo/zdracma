//! The types of `server/server_probe`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const concurrency = @import("commons/concurrency.zig");
const persistence = @import("commons/persistence.zig");
const http = @import("commons/protocol/http.zig");
const Process = @import("infrastructure/health.zig").process.Process;
const server_probe = @import("infrastructure/http/server/server_probe/server_probe.zig");
const sessions = @import("infrastructure/http/server/sessions.zig");

/// What the probe watches, all of it borrowed from the server; `max_connections` is the limit of HTTP, not of the pool.
pub const ServerProbe = struct {
    process: *const Process,
    pool: *persistence.postgresql.Pool,
    threads: *concurrency.ThreadPool,
    meter: *const http.Meter,
    sessions: *sessions.Sessions,
    max_connections: u32,
    /// The connections of HTTP open now; null until the server starts.
    connections: ?Connections = null,

    /// How many connections the HTTP server has open, asked of it at each sample.
    pub const Connections = struct {
        context: *const anyopaque,
        count_fn: *const fn (*const anyopaque) usize,
    };

    pub const probe = server_probe.probe;
    pub const sample = server_probe.sample;
    pub const database = server_probe.database;
};
