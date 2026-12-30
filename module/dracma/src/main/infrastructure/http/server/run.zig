// imports: 26
//! The server mode of `dracma`. Everything runs on one shared pool of threads, timed by one reactor: the HTTP server,
//! the upkeep of the database pool and whatever else turns asynchronous. SIGINT and SIGTERM end it in order: the
//! server, the upkeep, the database pool, the reactor, then the threads, each logging its closing. The screen
//! Administração watches it all: the requests are measured by the first filter (`meter`), the warnings and errors of
//! the log are kept in a ring (`recent`), and the probe reads the rest when asked.
const std = @import("std");

const reactor_module = @import("commons/concurrency/reactor.zig");
const logger = @import("commons/logger.zig");
const signals = @import("commons/process/signals.zig");
const static_files = @import("commons/web/static_files.zig");
const config = @import("infrastructure/config/config.zig");
const messages = @import("infrastructure/config/message_files.zig");

/// Scope of the log lines of this file.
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

    const recents = @import("commons/logger/recent_channel.zig");
    var recent: recents.RecentChannel = .{};
    try logger.addChannel(recent.channel());
    defer logger.removeChannel(recent.channel());
    const process = @import("infrastructure/health/process.zig").Process.begin(init.io, &recent);
    try persist(init, settings, .{ .reactor = &reactor, .threads = &threads, .process = &process }, while_running);
}

/// What the parts of the server share: the reactor, the threads, and the process for the screen Administração.
const Shared = struct {
    reactor: *reactor_module.Reactor,
    threads: *@import("commons/concurrency/thread_pool.zig").ThreadPool,
    process: *const @import("infrastructure/health/process.zig").Process,
    /// The claim on the database, once taken.
    claim: ?Claim = null,
};

/// The database pool, looked after on the reactor, while the server runs.
// coverage: off
fn persist(init: std.process.Init, settings: config.Config, shared: Shared, while_running: Hook) !void {
    const pg_driver = @import("commons/persistence/pooling/pg_driver.zig");
    var source = pg_driver.Source{
        .gpa = init.gpa,
        .io = init.io,
        .options = settings.database.options(init.environ_map.get("DRACMA_DB_PASSWORD") orelse ""),
    };
    // Shared with the other servers; refused while a `standalone` holds the database.
    const startup = @import("infrastructure/persistence/schema/startup.zig");
    var holder: startup.Holder = .{ .gpa = init.gpa, .io = init.io, .options = source.options, .kind = .shared };
    defer holder.release();
    if (!try holder.take()) {
        logger.@"error"(module_name, "database in use by a standalone dracma", .{});
        return error.DatabaseInUse;
    }
    try holder.keepInitialAdmin(settings.admin.password);
    // What an administrator kept on the screen comes before the file.
    var ready = settings;
    if (try holder.reloadPause()) |seconds| ready.session.reload_pause_s = seconds;
    var pool = try pg_driver.Pool.init(init.gpa, init.io, "main", pg_driver.factory(&source), settings.pool.overridden("main"));
    defer pool.deinit();

    const Periodic = @import("commons/concurrency/periodic.zig").Periodic;
    const every = pool.settings.maintenance_interval_ms;
    var upkeep = Periodic.init(shared.reactor, init.io, every, .{ .context = &pool, .run = pg_driver.Pool.lookAfter });
    try upkeep.start();
    defer upkeep.stop();
    // Writes are refused (`guard.zig`) from when the claim is seen lost until it is taken again.
    var watch = Periodic.init(shared.reactor, init.io, startup.watch_ms, .{ .context = &holder, .run = startup.Holder.watch });
    try watch.start();
    defer watch.stop();
    const claim: Claim = .{ .context = &holder, .held_fn = holding };
    var over: Shared = shared;
    over.claim = claim;
    try guarded(init, ready, over, &pool, while_running);
}

const Claim = @import("infrastructure/http/server/guard.zig").Guard.Claim;

// coverage: off
fn holding(context: *const anyopaque) bool {
    const startup = @import("infrastructure/persistence/schema/startup.zig");
    const holder: *const startup.Holder = @ptrCast(@alignCast(context));
    return holder.holding();
}

/// The sessions of the users and the guard of the routes, over the pool, while the server runs.
// coverage: off
// function_length: 120
fn guarded(init: std.process.Init, settings: config.Config, shared: Shared, pool: anytype, while_running: Hook) !void {
    const sessions = @import("infrastructure/http/server/sessions.zig");
    var open = sessions.Sessions.init(init.gpa, init.io, .{
        .idle_timeout_ms = settings.session.idle_timeout_ms,
        .max_failures = settings.session.max_failures,
        .reload_pause_s = settings.session.reload_pause_s,
    });
    defer open.deinit();

    const Periodic = @import("commons/concurrency/periodic.zig").Periodic;
    var sweep = Periodic.init(shared.reactor, init.io, sweep_ms, .{ .context = &open, .run = sessions.Sessions.lookAfter });
    try sweep.start();
    defer sweep.stop();

    const backends = @import("infrastructure/http/server/backend.zig");
    var gate = try backends.Postgres.gateFor(init.gpa, init.io, shared.threads.options.size);
    defer gate.deinit();
    const roles = settings.database.options("");
    var postgres: backends.Postgres = .{ .gpa = init.gpa, .io = init.io, .pool = pool, .gate = &gate, .roles = roles };
    const guards = @import("infrastructure/http/server/guard.zig");
    var guard: guards.Guard = .{ .sessions = &open, .backend = postgres.backend(), .claim = shared.claim };
    const AccessRoutes = @import("infrastructure/http/server/access_routes.zig").AccessRoutes;
    var routes: AccessRoutes = .{
        .sessions = &open,
        .backend = postgres.backend(),
        .signup = settings.session.signup,
        .admins = settings.admin.cpfs,
    };
    const LedgerRoutes = @import("infrastructure/http/server/ledger_routes.zig").LedgerRoutes;
    const ids = @import("domain/shared/id.zig");
    const device = ids.random(init.io);
    var ledgers: LedgerRoutes = .{ .backend = postgres.backend(), .io = init.io, .device = device };
    const ScreenRoutes = @import("infrastructure/http/server/screen_routes.zig").ScreenRoutes;
    var screens: ScreenRoutes = .{ .backend = postgres.backend(), .io = init.io, .device = device };
    var web = try webClient(init, settings.web);
    defer if (web.directory) |from| from.dir.close(init.io);

    const meters = @import("commons/protocol/http/meter.zig");
    var meter: meters.Meter = .{};
    const ServerProbe = @import("infrastructure/http/server/server_probe.zig").ServerProbe;
    var probe: ServerProbe = .{
        .process = shared.process,
        .pool = pool,
        .threads = shared.threads,
        .meter = &meter,
        .sessions = &open,
        .max_connections = settings.http.max_connections,
    };
    const AdminRoutes = @import("infrastructure/http/server/admin_routes.zig").AdminRoutes;
    var totals: @import("infrastructure/persistence/totals_recount.zig").ServerTotals = .{ .pool = pool };
    var recounts: @import("application/usecases/recounts.zig").Recounts = .{ .keeper = totals.keeper(), .clock = shared.process.clock() };
    var admin: AdminRoutes = .{
        .sessions = &open,
        .backend = postgres.backend(),
        .use_case = .{ .admins = settings.admin.cpfs, .sudo_ms = settings.admin.sudo_ms, .probe = probe.probe(), .recounts = &recounts },
        .process = shared.process,
    };
    const api: Api = .{
        .routes = &routes,
        .ledgers = &ledgers,
        .screens = &screens,
        .admin = &admin,
        .guard = &guard,
        .web = &web,
        .meter = &meter,
        .probe = &probe,
    };
    try serve(init, settings.http, shared.reactor, api, while_running);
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

/// What the server answers: the files of the web client, then the guard, then the routes; each URL asked is logged first.
const Api = struct {
    routes: *@import("infrastructure/http/server/access_routes.zig").AccessRoutes,
    ledgers: *@import("infrastructure/http/server/ledger_routes.zig").LedgerRoutes,
    screens: *@import("infrastructure/http/server/screen_routes.zig").ScreenRoutes,
    admin: *@import("infrastructure/http/server/admin_routes.zig").AdminRoutes,
    guard: *@import("infrastructure/http/server/guard.zig").Guard,
    web: *static_files.StaticFiles,
    meter: *@import("commons/protocol/http/meter.zig").Meter,
    probe: *@import("infrastructure/http/server/server_probe.zig").ServerProbe,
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
    try api.admin.register(&router);
    const filters = [_]@import("commons/protocol/http/server.zig").Filter{
        @import("infrastructure/http/server/request_log.zig").filter,
        api.meter.filter(),
        api.web.filter(),
        api.guard.filter()
    };

    const Dispatcher = @import("commons/web/dispatcher.zig").Dispatcher;
    var dispatcher = Dispatcher{ .router = &router };

    const Server = @import("commons/protocol/http/server.zig").Server;
    var server = Server.init(init.gpa, init.io, .{
        .handler = dispatcher.handler(),
        .on_failure = @import("infrastructure/http/server/guard.zig").failure,
        .filters = &filters,
        .address = http.address,
        .max_connections = http.max_connections,
        .keep_alive_timeout_ms = http.keep_alive_timeout_ms,
        .request_timeout_ms = http.request_timeout_ms,
        .arrival_timeout_ms = http.arrival_timeout_ms,
        .limits = .{ .body_of = @import("infrastructure/http/server/guard.zig").bodyOf },
    });
    api.probe.connections = .{ .context = &server, .count_fn = openCount };
    try server.start(http.port, reactor);
    defer server.stop();
    logger.info(module_name, "listening on {s} port {d}, up to {d} connections", .{ http.address, server.port(), http.max_connections });
    var address: [128]u8 = undefined;
    const url = try @import("infrastructure/http/server/web_client.zig").url(&address, http.address, server.port());
    logger.info(module_name, "web interface available at: {s}", .{url});
    if (while_running) |body| return body(init);
    logger.info(module_name, "{s} received, shutting down", .{signals.wait()});
}

// coverage: off
fn openCount(context: *const anyopaque) usize {
    const Server = @import("commons/protocol/http/server.zig").Server;
    const server: *const Server = @ptrCast(@alignCast(context));
    return server.openCount();
}

/// The configuration file `messages.load` reads too; its strings live as long as the process.
// coverage: off
fn load(init: std.process.Init) !config.Config {
    const arena = init.arena.allocator();
    const path = init.environ_map.get("DRACMA_CONFIG") orelse try messages.beside(arena, init.io);
    const text = try std.Io.Dir.cwd().readFileAlloc(init.io, path, arena, .limited(1 << 20));
    return config.parse(arena, text);
}
