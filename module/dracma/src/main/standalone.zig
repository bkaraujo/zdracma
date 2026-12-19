// imports: 14
//! The standalone mode: the interface calls the use cases directly, with no HTTP service. This is the composition root:
//! it opens the database pool and builds, from the ports to the screens, the repositories of the chart and of the
//! transactions, the use case and the facades of the Plano de contas and of the Extrato; and the access context (who
//! signs in, the ledgers and who is in them), whose sessions log in with the user's own role. The password of the
//! database comes from `DRACMA_DB_PASSWORD`, never from the file.
const std = @import("std");

const logger = @import("commons/logger.zig");
const pg_driver = @import("commons/persistence/pooling/pg_driver.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const ids = @import("domain/shared/id.zig");
const config = @import("infrastructure/config/config.zig");
const PostgresChartRepository = @import("infrastructure/persistence/postgres_chart_repository.zig").PostgresChartRepository;
const PostgresTransactionRepository = @import("infrastructure/persistence/postgres_transaction_repository.zig").PostgresTransactionRepository;
const LocalChartFacade = @import("infrastructure/ui/screens/facade/local/local_chart_facade.zig").LocalChartFacade;
const LocalEntryFacade = @import("infrastructure/ui/screens/facade/local/local_entry_facade.zig").LocalEntryFacade;
const locals = @import("infrastructure/ui/screens/facade/local/local_access_facade.zig");
const startup = @import("infrastructure/persistence/schema/startup.zig");
const client = @import("infrastructure/ui/run.zig");

const module_name: []const u8 = "dracma.standalone";

/// Runs the interface until it closes. First it claims the database alone and migrates it: a database that is down
/// stops it here; one that another `dracma` uses opens Entrar with its warning, until Tentar de novo takes it. The pool
/// connects when a screen over the database first asks.
// coverage: off
pub fn run(init: std.process.Init, text: []const u8) !void {
    const settings = try config.parse(init.arena.allocator(), text);
    var source = pg_driver.Source{
        .gpa = init.gpa,
        .io = init.io,
        .options = settings.database.options(init.environ_map.get("DRACMA_DB_PASSWORD") orelse ""),
    };
    // While this runs, no other `dracma` uses the database; the schemas are brought up to date before any screen reads.
    var holder: startup.Holder = .{ .gpa = init.gpa, .io = init.io, .options = source.options, .kind = .exclusive };
    defer holder.release();
    if (!try holder.take()) logger.warn(module_name, "database in use by another dracma: waiting on Entrar", .{});
    var pool = try pg_driver.Pool.init(init.gpa, init.io, "main", pg_driver.factory(&source), settings.pool.overridden("main"));
    defer pool.deinit();

    var charts: PostgresChartRepository = .{ .pool = &pool };
    var transactions: PostgresTransactionRepository = .{ .pool = &pool };
    var roots: [5]ids.Id = undefined;
    for (&roots) |*root| root.* = ids.random(init.io);
    var ledger = try ledgers.Ledger.init(init.gpa, ids.random(init.io), roots);
    defer ledger.deinit();
    const use_case: @import("application/usecases/ledger_use_case.zig").LedgerUseCase = .{
        .ledger = &ledger,
        .charts = charts.repository(),
        .transactions = transactions.repository(),
    };
    // This process is the only writer: the ledger is read once, and the writes keep it up to date.
    var cache: LocalChartFacade.Cache = .{ .ttl_ms = settings.standalone.cache_ttl_ms };
    var chart: LocalChartFacade = .{ .gpa = init.gpa, .use_case = use_case, .cache = &cache };
    var entries: LocalEntryFacade = .{ .gpa = init.gpa, .use_case = use_case, .cache = &cache };

    var directory: @import("infrastructure/persistence/postgres_access_directory.zig").PostgresAccessDirectory = .{
        .gpa = init.gpa,
        .io = init.io,
        .options = source.options,
    };
    defer directory.deinit();
    var access: locals.LocalAccessFacade = .{
        .use_case = .{ .directory = directory.directory() },
        .claimer = .{ .context = &holder, .take_fn = take },
    };

    logger.info(module_name, "standalone: the interface calls the use cases, no HTTP", .{});
    client.runWith(init, .{ .chart = chart.facade(), .entries = entries.facade(), .access = access.facade() });
}

/// Tentar de novo: the claim, if the other `dracma` let go.
// coverage: off
fn take(context: *anyopaque) bool {
    const holder: *startup.Holder = @ptrCast(@alignCast(context));
    return holder.take() catch |err| {
        logger.warn(module_name, "database not claimed: {t}", .{err});
        return false;
    };
}
