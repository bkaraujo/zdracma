//! The server mode of `dracma`.
const module_name: []const u8 = "server";

const std = @import("std");
const messages = @import("domain/messages.zig");
const logger = @import("commons/logger.zig");
const config = @import("config.zig");

// coverage: off
pub fn run(init: std.process.Init, text: []const u8, while_running: ?*const fn (std.process.Init) void) !void {
    logger.init(init.gpa);
    defer logger.deinit();
    const catalog = try messages.load(init.gpa, init.io, init.environ_map.get("DRACMA_CONFIG"));
    defer catalog.deinit(init.gpa);
    const settings = try config.parse(init.arena.allocator(), text);

    const pg_driver = @import("commons/persistence/pooling/pg_driver.zig");
    var source = pg_driver.Source{
        .gpa = init.gpa,
        .io = init.io,
        .options = settings.database.options(init.environ_map.get("DRACMA_DB_PASSWORD") orelse ""),
    };

    const pool_module = @import("commons/persistence/pooling/pool.zig");
    var pool = pool_module.Pool.init(init.gpa, init.io, pg_driver.driver(&source), settings.pool.overridden("main"));
    defer pool.deinit();

    const Keeper = @import("commons/persistence/pooling/keeper.zig").Keeper;
    var keeper = Keeper.init(&pool, init.io);
    try keeper.start();
    defer keeper.stop();
    try serve(init, settings.http, while_running);
}

/// Runs the HTTP server until `while_running` returns, or forever without it; no routes yet, so every request is a 404.
// coverage: off
fn serve(init: std.process.Init, http: config.Http, while_running: ?*const fn (std.process.Init) void) !void {
    const Router = @import("commons/web/router.zig").Router;
    var router = Router.init(init.gpa);
    defer router.deinit();

    const Dispatcher = @import("commons/web/dispatcher.zig").Dispatcher;
    var dispatcher = Dispatcher{ .router = &router };

    const Server = @import("commons/protocol/http/server.zig").Server;
    var server = Server.init(init.gpa, init.io, .{
        .handler = dispatcher.handler(),
        .pool = .{
            .min_idle = http.min_idle,
            .max_size = http.max_size,
            .queue_size = http.queue_size,
            .idle_timeout_ms = http.idle_timeout_ms,
        },
        .keep_alive_timeout_ms = http.keep_alive_timeout_ms,
    });
    try server.start(http.port);
    defer server.stop();
    logger.info(module_name, "listening on port {d} with {d} to {d} workers", .{ server.port(), http.min_idle, http.max_size });
    if (while_running) |body| body(init) else server.wait();
}

/// The configuration file `messages.load` reads too; its strings live as long as the process.
// coverage: off
fn load(init: std.process.Init) !config.Config {
    const arena = init.arena.allocator();
    const path = init.environ_map.get("DRACMA_CONFIG") orelse try messages.beside(arena, init.io);
    const text = try std.Io.Dir.cwd().readFileAlloc(init.io, path, arena, .limited(1 << 20));
    return config.parse(arena, text);
}
