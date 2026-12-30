//! The client mode: the interface calls the server of `dracma.client.api` (`application.yaml`) over HTTP. This is the
//! composition root: it builds the HTTP client of `commons` (HTTP/2, or 1.1 when the server does not speak it), the
//! facade of the screens of access and the store of the ledger chosen, both on the server. Without `dracma.client.api`
//! the interface keeps the book of this device, as before there was a server.
const std = @import("std");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma";

/// Runs the interface until it closes. A server that cannot be reached opens Entrar with its warning, until Tentar
/// de novo reaches it.
// coverage: off
pub fn run(init: std.process.Init, text: []const u8) !void {
    const config = @import("infrastructure/config/config.zig");
    const settings = try config.parse(init.arena.allocator(), text);

    const logger = @import("commons/logger.zig");
    const ui = @import("infrastructure/ui/run.zig");
    if (settings.client.api.len == 0) {
        logger.info(module_name, "no dracma.client.api: the book of this device", .{});
        return ui.run(init);
    }
    const where = config.endpoint(settings.client.api) catch |err| {
        logger.@"error"(module_name, "dracma.client.api must be http://host:port (the TLS is the reverse proxy's)", .{});
        return err;
    };

    const reach: @import("commons/protocol/http.zig").ClientConfig = .{
        .host = where.host,
        .port = where.port,
        .timeout_ms = settings.client.timeout_ms,
        .connect_timeout_ms = settings.client.connect_timeout_ms,
    };
    // Two connections: what is changed goes over one, what is only read over the other, so that neither waits.
    var http = @import("commons/protocol/http.zig").Client.init(init.gpa, init.io, reach);
    defer http.deinit();
    var other = @import("commons/protocol/http.zig").Client.init(init.gpa, init.io, reach);
    defer other.deinit();
    const remotes = @import("infrastructure/http/client/remote.zig");
    var remote: remotes.Remote = .{ .gpa = init.gpa, .transport = remotes.transportOf(&http) };
    defer remote.deinit();
    var access: @import("infrastructure/http/client/remote_access_facade.zig").RemoteAccessFacade = .{ .remote = &remote };
    defer access.deinit();
    var ledgers: @import("infrastructure/http/client/remote_ledger_store.zig").RemoteLedgerStore = .{ .remote = &remote };
    defer ledgers.deinit();
    // What the screens show goes with each change and comes back with its answer: nothing is read again after it.
    var views: @import("infrastructure/http/client/screen_views.zig").ScreenViews = .{ .gpa = init.gpa };
    defer views.deinit();
    ledgers.views = &views;
    var admin: @import("infrastructure/http/client/remote_admin_facade.zig").RemoteAdminFacade = .{ .remote = &remote };

    var reader: remotes.Remote = .{ .gpa = init.gpa, .transport = remotes.transportOf(&other), .of = &remote };
    defer reader.deinit();
    var reading_access: @TypeOf(access) = .{ .remote = &reader };
    defer reading_access.deinit();
    var reading_ledgers: @TypeOf(ledgers) = .{ .remote = &reader, .of = &ledgers };
    defer reading_ledgers.deinit();
    var reading_admin: @TypeOf(admin) = .{ .remote = &reader };
    var reports: @import("infrastructure/http/client/remote_report_facade.zig").RemoteReportFacade = .{ .remote = &reader, .views = &views };

    logger.info(module_name, "client of {s}:{d}", .{ where.host, where.port });
    // As Entrar names it: the host, and the port when it is not that of http.
    const arena = init.arena.allocator();
    const server = if (where.port == 80) where.host else try std.fmt.allocPrint(arena, "{s}:{d}", .{ where.host, where.port });
    ui.runWith(init, .{
        .access = access.facade(),
        .ledgers = ledgers.store(),
        .server = server,
        .admin = admin.facade(),
        .reports = reports.facade(),
        .reading = .{ .access = reading_access.facade(), .ledgers = reading_ledgers.store(), .admin = reading_admin.facade() },
    });
}
