// imports: 8
//! The standalone mode: the interface calls the use cases directly, with no HTTP service. This is the composition root:
//! it claims the database and builds the access context (who signs in, the ledgers and who is in them), whose session
//! logs in with the user's own role, and the store of the ledger chosen (the schema `finance`), read and written on that
//! same session: every screen reads and writes that ledger. The password of the database comes from
//! `DRACMA_DB_PASSWORD`, never from the file.
const std = @import("std");

const logger = @import("commons/logger.zig");
const config = @import("infrastructure/config/config.zig");
const locals = @import("infrastructure/ui/screens/facade/local/local_access_facade.zig");
const startup = @import("infrastructure/persistence/schema/startup.zig");
const client = @import("infrastructure/ui/run.zig");

const module_name: []const u8 = "dracma.standalone";

/// Runs the interface until it closes. First it claims the database alone and migrates it: a database that is down
/// stops it here; one that another `dracma` uses opens Entrar with its warning, until Tentar de novo takes it.
// coverage: off
pub fn run(init: std.process.Init, text: []const u8) !void {
    const settings = try config.parse(init.arena.allocator(), text);
    const options = settings.database.options(init.environ_map.get("DRACMA_DB_PASSWORD") orelse "");
    // While this runs, no other `dracma` uses the database; the schemas are brought up to date before any screen reads.
    var holder: startup.Holder = .{ .gpa = init.gpa, .io = init.io, .options = options, .kind = .exclusive };
    defer holder.release();
    if (!try holder.take()) logger.warn(module_name, "database in use by another dracma: waiting on Entrar", .{});

    var directory: @import("infrastructure/persistence/postgres_access_directory.zig").PostgresAccessDirectory = .{
        .gpa = init.gpa,
        .io = init.io,
        .options = options,
    };
    defer directory.deinit();
    var access: locals.LocalAccessFacade = .{
        .use_case = .{ .directory = directory.directory() },
        .claimer = .{ .context = &holder, .take_fn = take },
    };
    var ledgers: @import("infrastructure/persistence/finance_ledger.zig").FinanceLedger = .{ .directory = &directory };

    logger.info(module_name, "standalone: the interface calls the use cases, no HTTP", .{});
    client.runWith(init, .{ .access = access.facade(), .ledgers = ledgers.store() });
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
