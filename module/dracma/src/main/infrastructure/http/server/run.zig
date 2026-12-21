// imports: 21
//! The server mode of `dracma`. Everything runs on one shared pool of threads, timed by one reactor: the HTTP server,
//! the upkeep of the database pool and whatever else turns asynchronous. SIGINT and SIGTERM end it in order: the
//! server, the upkeep, the database pool, the reactor, then the threads, each logging its closing.
const std = @import("std");

const reactor_module = @import("commons/concurrency/reactor.zig");
const logger = @import("commons/logger.zig");
const signals = @import("commons/process/signals.zig");
const static_files = @import("commons/web/static_files.zig");
const config = @import("infrastructure/config/config.zig");
const messages = @import("domain/shared/messages.zig");

const module_name: []const u8 = "dracma.infrastructure.http.server";

/// Reactor slots beyond one per connection: the listener, the upkeeps and room to spare.
const spare_slots = 64;

/// How often the sessions idle too long are ended.
const sweep_ms = 60_000;

/// What `run` calls once the server listens, in place of waiting for a signal (tests and the standalone mode).
const Hook = ?*const fn (std.process.Init) void;

// coverage: off
pub fn run(init: std.process.Init, text: []const u8, while_running: Hook) !void {
    try signals.block();
    defer signals.unblock();
    const catalog = try messages.load(init.gpa, init.io, init.environ_map.get("DRACMA_CONFIG"));
    defer catalog.deinit(init.gpa);
    const settings = try config.parse(init.arena.allocator(), text);

    const thread_pool = @import("commons/concurrency/thread_pool.zig");
    var threads = try thread_pool.ThreadPool.init(init.gpa, init.io, settings.threads);
    defer threads.deinit();
    try threads.start();

    const slots = @as(u32, settings.http.max_connections) + spare_slots;
    var reactor = try reactor_module.Reactor.init(init.gpa, init.io, &threads, .{ .slots = slots });
    defer reactor.deinit();
    try reactor.start();
    try persist(init, settings, &reactor, while_running);
}

/// The database pool, looked after on the reactor, while the server runs.
// coverage: off
fn persist(init: std.process.Init, settings: config.Config, reactor: *reactor_module.Reactor, while_running: Hook) !void {
    const pg_driver = @import("commons/persistence/pooling/pg_driver.zig");
    var source = pg_driver.Source{
        .gpa = init.gpa,
        .io = init.io,
        .options = settings.database.options(init.environ_map.get("DRACMA_DB_PASSWORD") orelse ""),
    };
    // Shared with the other servers; refused while a `standalone` holds the database.
    const startup = @import("infrastructure/persistence/schema/startup.zig");
    const claimed = try startup.prepare(init.gpa, init.io, source.options, .shared);
    defer claimed.close();
    var pool = try pg_driver.Pool.init(init.gpa, init.io, "main", pg_driver.factory(&source), settings.pool.overridden("main"));
    defer pool.deinit();

    const Periodic = @import("commons/concurrency/periodic.zig").Periodic;
    var upkeep = Periodic.init(reactor, init.io, pool.settings.maintenance_interval_ms, .{ .context = &pool, .run = pg_driver.Pool.lookAfter });
    try upkeep.start();
    defer upkeep.stop();
    try guarded(init, settings, reactor, &pool, while_running);
}

/// The sessions of the users and the guard of the routes, over the pool, while the server runs.
// coverage: off
fn guarded(init: std.process.Init, settings: config.Config, reactor: *reactor_module.Reactor, pool: anytype, while_running: Hook) !void {
    const sessions = @import("infrastructure/http/server/sessions.zig");
    var open = sessions.Sessions.init(init.gpa, init.io, .{
        .idle_timeout_ms = settings.session.idle_timeout_ms,
        .max_failures = settings.session.max_failures,
    });
    defer open.deinit();

    const Periodic = @import("commons/concurrency/periodic.zig").Periodic;
    var sweep = Periodic.init(reactor, init.io, sweep_ms, .{ .context = &open, .run = sessions.Sessions.lookAfter });
    try sweep.start();
    defer sweep.stop();

    const backends = @import("infrastructure/http/server/backend.zig");
    var postgres: backends.Postgres = .{ .gpa = init.gpa, .io = init.io, .pool = pool };
    const guards = @import("infrastructure/http/server/guard.zig");
    var guard: guards.Guard = .{ .sessions = &open, .backend = postgres.backend() };
    const AccessRoutes = @import("infrastructure/http/server/access_routes.zig").AccessRoutes;
    var routes: AccessRoutes = .{ .sessions = &open, .backend = postgres.backend(), .signup = settings.session.signup };
    const LedgerRoutes = @import("infrastructure/http/server/ledger_routes.zig").LedgerRoutes;
    const ids = @import("domain/shared/id.zig");
    const device = ids.random(init.io);
    var ledgers: LedgerRoutes = .{ .backend = postgres.backend(), .io = init.io, .device = device };
    const ScreenRoutes = @import("infrastructure/http/server/screen_routes.zig").ScreenRoutes;
    var screens: ScreenRoutes = .{ .backend = postgres.backend(), .io = init.io, .device = device };
    var web = try webClient(init, settings.web);
    defer if (web.directory) |from| from.dir.close(init.io);
    const api: Api = .{ .routes = &routes, .ledgers = &ledgers, .screens = &screens, .guard = &guard, .web = &web };
    try serve(init, settings.http, reactor, api, while_running);
}

/// The web client: the files built into the binary or, in development, the ones of `web.directory`.
// coverage: off
fn webClient(init: std.process.Init, web: config.Web) !static_files.StaticFiles {
    const web_client = @import("infrastructure/http/server/web_client.zig");

    if (web.directory.len == 0) {
        logger.info(module_name, "web client built in ({d} files)", .{web_client.files.len});
        return web_client.of(null);
    }
    const dir = try std.Io.Dir.cwd().openDir(init.io, web.directory, .{});
    logger.info(module_name, "web client read from {s}", .{web.directory});
    return web_client.of(.{ .dir = dir, .io = init.io });
}

/// What the server answers: the files of the web client, then the guard, then the routes.
const Api = struct {
    routes: *@import("infrastructure/http/server/access_routes.zig").AccessRoutes,
    ledgers: *@import("infrastructure/http/server/ledger_routes.zig").LedgerRoutes,
    screens: *@import("infrastructure/http/server/screen_routes.zig").ScreenRoutes,
    guard: *@import("infrastructure/http/server/guard.zig").Guard,
    web: *static_files.StaticFiles,
};

/// Runs the HTTP server until `while_running` returns, or until SIGINT or SIGTERM without it.
// coverage: off
fn serve(init: std.process.Init, http: config.Http, reactor: *reactor_module.Reactor, api: Api, while_running: Hook) !void {
    const Router = @import("commons/web/router.zig").Router;
    var router = Router.init(init.gpa);
    defer router.deinit();
    try api.routes.register(&router);
    try api.ledgers.register(&router);
    try api.screens.register(&router);
    const filters = [_]@import("commons/protocol/http/server.zig").Filter{ api.web.filter(), api.guard.filter() };

    const Dispatcher = @import("commons/web/dispatcher.zig").Dispatcher;
    var dispatcher = Dispatcher{ .router = &router };

    const Server = @import("commons/protocol/http/server.zig").Server;
    var server = Server.init(init.gpa, init.io, .{
        .handler = dispatcher.handler(),
        .filters = &filters,
        .max_connections = http.max_connections,
        .keep_alive_timeout_ms = http.keep_alive_timeout_ms,
        .request_timeout_ms = http.request_timeout_ms,
        // A file of a bank to import goes up to 10 MiB (`importing/reader.zig`), in Protocol Buffers.
        .limits = .{ .max_body = 12 * 1024 * 1024 },
    });
    try server.start(http.port, reactor);
    defer server.stop();
    logger.info(module_name, "listening on port {d}, up to {d} connections", .{ server.port(), http.max_connections });
    if (while_running) |body| return body(init);
    logger.info(module_name, "{s} received, shutting down", .{signals.wait()});
}

/// The configuration file `messages.load` reads too; its strings live as long as the process.
// coverage: off
fn load(init: std.process.Init) !config.Config {
    const arena = init.arena.allocator();
    const path = init.environ_map.get("DRACMA_CONFIG") orelse try messages.beside(arena, init.io);
    const text = try std.Io.Dir.cwd().readFileAlloc(init.io, path, arena, .limited(1 << 20));
    return config.parse(arena, text);
}
