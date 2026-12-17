//! The standalone mode: the interface calls the use cases directly, with no HTTP service. This is the composition root:
//! it opens the database pool and builds, from the port to the screen, the repository of the chart, the use case and the
//! facade of the Plano de contas. The password of the database comes from `DRACMA_DB_PASSWORD`, never from the file.
const std = @import("std");

const logger = @import("commons/logger.zig");
const pg_driver = @import("commons/persistence/pooling/pg_driver.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const ids = @import("domain/shared/id.zig");
const config = @import("infrastructure/config/config.zig");
const PostgresChartRepository = @import("infrastructure/persistence/postgres_chart_repository.zig").PostgresChartRepository;
const LocalChartFacade = @import("infrastructure/ui/screens/facade/local/local_chart_facade.zig").LocalChartFacade;
const client = @import("infrastructure/ui/run.zig");

const module_name: []const u8 = "dracma.standalone";

/// Runs the interface until it closes. The pool connects when the Plano de contas first asks: a database that is down
/// shows on that screen, and asking again tries again.
// coverage: off
pub fn run(init: std.process.Init, text: []const u8) !void {
    const settings = try config.parse(init.arena.allocator(), text);
    var source = pg_driver.Source{
        .gpa = init.gpa,
        .io = init.io,
        .options = settings.database.options(init.environ_map.get("DRACMA_DB_PASSWORD") orelse ""),
    };
    var pool = try pg_driver.Pool.init(init.gpa, init.io, "main", pg_driver.factory(&source), settings.pool.overridden("main"));
    defer pool.deinit();

    var repository: PostgresChartRepository = .{ .pool = &pool };
    var roots: [5]ids.Id = undefined;
    for (&roots) |*root| root.* = ids.random(init.io);
    var ledger = try ledgers.Ledger.init(init.gpa, ids.random(init.io), roots);
    defer ledger.deinit();
    var local: LocalChartFacade = .{ .gpa = init.gpa, .use_case = .{ .ledger = &ledger, .charts = repository.repository() } };

    logger.info(module_name, "standalone: the interface calls the use cases, no HTTP", .{});
    client.runWith(init, local.facade());
}
