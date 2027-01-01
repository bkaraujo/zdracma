//! The types of `server/run`.
const std = @import("std");

const concurrency = @import("commons/concurrency.zig");
const web = @import("commons/web.zig");
const Claim = @import("infrastructure/http/server/guard.zig").Guard.Claim;

/// What `run` calls once the server listens, in place of waiting for a signal (tests and the standalone mode).
pub const Hook = ?*const fn (std.process.Init) void;

/// What the parts of the server share: the reactor, the threads, and the process for the screen Administração.
pub const Shared = struct {
    reactor: *concurrency.Reactor,
    threads: *concurrency.ThreadPool,
    process: *const @import("infrastructure/health.zig").process.Process,
    /// The claim on the database, once taken.
    claim: ?Claim = null,
};

/// What the server answers: the files of the web client, then the guard, then the routes; each URL asked is logged first.
pub const Api = struct {
    routes: *@import("infrastructure/http/server/access_routes.zig").AccessRoutes,
    ledgers: *@import("infrastructure/http/server/ledger_routes.zig").LedgerRoutes,
    screens: *@import("infrastructure/http/server/screen_routes.zig").ScreenRoutes,
    admin: *@import("infrastructure/http/server/admin_routes.zig").AdminRoutes,
    guard: *@import("infrastructure/http/server/guard.zig").Guard,
    web: *web.filter.StaticFiles,
    meter: *@import("commons/protocol/http.zig").Meter,
    probe: *@import("infrastructure/http/server/server_probe.zig").ServerProbe,
};
