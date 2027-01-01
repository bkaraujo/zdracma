//! The types of `server/backend`. The functions are in the other files of the directory; a type names the ones that are
//! its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("application/access.zig");
const AccessDirectory = @import("application/access.zig").directory.AccessDirectory;
const SharedLedger = @import("application/ledger.zig").SharedLedger;
const Id = @import("domain/shared.zig").id.Id;
const backends = @import("infrastructure/http/server/backend/backend.zig");
const postgres = @import("infrastructure/http/server/backend/postgres.zig");

/// One transaction: what the request reads and writes through `directory` and `ledger`.
pub const Unit = struct {
    directory: AccessDirectory,
    ledger: SharedLedger,
    context: *anyopaque,
    finish_fn: *const fn (*anyopaque, bool) anyerror!void,
    signed_fn: *const fn (*anyopaque) ?Id,

    pub const finish = backends.finish;
    pub const abandon = backends.abandon;
    pub const signed = backends.signed;
};

/// The port itself: what the guard and the routes hold. `context` is of the implementation and must outlive it.
pub const Backend = struct {
    context: *anyopaque,
    begin_fn: *const fn (*anyopaque, Allocator, ?access.Actor) anyerror!Unit,
    role_fn: *const fn (*anyopaque, Id, Id) anyerror!?access.Role,

    pub const begin = backends.begin;
    pub const roleOf = backends.roleOf;
};

/// The backend of the server: the shared pool of PostgreSQL connections, logged in as the owner of the database.
pub const Postgres = struct {
    gpa: Allocator,
    io: std.Io,
    pool: *pg.Pool,
    /// How many passwords are worked out at once (`gateFor`).
    gate: ?*concurrency.Gate = null,
    /// Where a user made by the standalone mode signs in the first time (`ServerAccessDirectory.roles`).
    roles: ?pg.Options = null,

    pub const concurrency = @import("commons/concurrency.zig");
    pub const persistence = @import("commons/persistence.zig");
    pub const pg = persistence.postgresql;
    pub const Directory = @import("infrastructure/persistence.zig").server_access_directory.ServerAccessDirectory;
    pub const rows = @import("infrastructure/persistence.zig").access_rows;

    pub const begin_statement = "begin isolation level repeatable read";

    /// How long a password waits for its turn.
    pub const patience_ms = 10_000;

    /// The state of one request, the `context` of its `Unit`; it lives in the arena of the request.
    pub const Open = struct {
        owner: *Postgres,
        /// Taken at the first statement of the request; null until then and once given back.
        lease: ?pg.Pool.Lease = null,
        directory: Directory,
        ledger: @import("infrastructure/persistence.zig").ServerLedger,

        pub const link = backends.link;
    };

    pub const gateFor = postgres.gateFor;
    pub const backend = postgres.backend;
    pub const acquire = postgres.acquire;
    pub const release = postgres.release;
    pub const finish = postgres.finish;
};
