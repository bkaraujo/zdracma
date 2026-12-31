//! The standalone mode: the interface calls the use cases directly, with no HTTP service. This is the composition root:
//! it claims the database (watched while the mode runs: a claim that is lost stops the writes until it is taken again)
//! and builds the access context (who signs in, the ledgers and who is in them), whose session logs in with the user's
//! own role, and the store of the ledger chosen (the schema `finance`), read and written on that same session: every
//! screen writes that ledger, and shows only the part of it that it reads, as the server does. The password of the
//! database comes from `DRACMA_DB_PASSWORD`, never from the file. Administração, for the logins of `dracma.admin.cpfs`,
//! shows the health of this process and of the database (`persistence/standalone_probe.zig`).
const std = @import("std");

const logger = @import("commons/logger.zig");
const startup = @import("infrastructure/persistence/schema/startup.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma";

/// Runs the interface until it closes. First it claims the database alone and migrates it: a database that is down
/// stops it here; one that another `dracma` uses opens Entrar with its warning, until Tentar de novo takes it.
// coverage: off
pub fn run(init: std.process.Init, text: []const u8) !void {
    const config = @import("infrastructure/config/config.zig");
    const settings = try config.parse(init.arena.allocator(), text);
    const options = settings.database.options(init.environ_map.get("DRACMA_DB_PASSWORD") orelse "");
    // While this runs, no other `dracma` uses the database; the schemas are brought up to date before any screen reads.
    var holder: startup.Holder = .{ .gpa = init.gpa, .io = init.io, .options = options, .kind = .exclusive };
    defer holder.release();
    if (!try holder.take()) logger.warn(module_name, "database in use by another dracma: waiting on Entrar", .{});
    var watch: startup.Watch = undefined;
    try watch.start(&holder);
    defer watch.stop();

    var directory: @import("infrastructure/persistence/postgres_access_directory.zig").PostgresAccessDirectory = .{
        .gpa = init.gpa,
        .io = init.io,
        .options = options,
        .holder = &holder,
    };
    defer directory.deinit();
    // A second session of the same user, which only reads: the lists and the opening of a ledger do not wait for a change.
    var reader: @TypeOf(directory) = .{ .gpa = init.gpa, .io = init.io, .options = options, .holder = &holder };
    directory.twin = &reader;

    const locals = @import("infrastructure/ui/screens/facade/local/local_access_facade.zig");
    var access: locals.LocalAccessFacade = .{
        .use_case = .{ .directory = directory.directory() },
        .claimer = .{ .context = &holder, .take_fn = take },
        .admins = settings.admin.cpfs,
    };
    var ledgers: @import("infrastructure/persistence/finance_ledger.zig").FinanceLedger = .{ .directory = &directory };
    var reading_access: locals.LocalAccessFacade = .{ .use_case = .{ .directory = reader.directory() } };
    var reading_ledgers: @TypeOf(ledgers) = .{ .directory = &reader, .of = &ledgers };
    var reports: @import("infrastructure/ui/screens/facade/local/local_report_facade.zig").LocalReportFacade = .{
        .use_case = .{ .parts = reading_ledgers.parts() },
    };

    var recent: logger.RecentChannel = .{};
    try logger.addChannel(recent.channel());
    defer logger.removeChannel(recent.channel());
    const process = Process.begin(init.io, &recent);
    var probe: @import("infrastructure/persistence/standalone_probe.zig").StandaloneProbe = .{
        .process = &process,
        .holder = &holder,
        .directory = &directory,
    };
    var totals: @import("infrastructure/persistence/totals_recount.zig").SessionTotals = .{ .directory = &directory };
    var recounts: @import("application/usecases/recounts.zig").Recounts = .{ .keeper = totals.keeper(), .clock = process.clock() };
    var admin: @import("infrastructure/ui/screens/facade/local/local_admin_facade.zig").LocalAdminFacade = .{
        .use_case = .{ .admins = settings.admin.cpfs, .sudo_ms = settings.admin.sudo_ms, .probe = probe.probe(), .recounts = &recounts },
        .verifier = .{ .context = &directory, .login_fn = signedLogin, .verify_fn = verify },
        .clock = .{ .context = &process, .now_fn = nowOf, .text_fn = aheadOf },
        .max_failures = settings.session.max_failures,
    };

    logger.info(module_name, "standalone: the interface calls the use cases, no HTTP", .{});

    const client = @import("infrastructure/ui/run.zig");
    client.runWith(init, .{
        .access = access.facade(),
        .ledgers = ledgers.store(),
        .admin = admin.facade(),
        .admin_target = @import("domain/shared.zig").messages.text("app.admin.target.standalone"),
        .reports = reports.facade(),
        // Administração stays with the changes: the mode it keeps is read and written by the same facade.
        .reading = .{ .access = reading_access.facade(), .ledgers = reading_ledgers.store() },
    });
}

const Process = @import("infrastructure/health/process.zig").Process;
const Directory = @import("infrastructure/persistence/postgres_access_directory.zig").PostgresAccessDirectory;

// coverage: off
fn signedLogin(context: *anyopaque) []const u8 {
    const directory: *Directory = @ptrCast(@alignCast(context));
    return directory.signedLogin();
}

// coverage: off
fn verify(context: *anyopaque, login: []const u8, password: []const u8) anyerror!bool {
    const directory: *Directory = @ptrCast(@alignCast(context));
    return directory.verify(login, password);
}

// coverage: off
fn nowOf(context: *const anyopaque) i64 {
    const process: *const Process = @ptrCast(@alignCast(context));
    const processes = @import("infrastructure/health/process.zig");
    return processes.monotonicMs(process.io);
}

// coverage: off
fn aheadOf(context: *const anyopaque, scratch: std.mem.Allocator, ms_ahead: i64) std.mem.Allocator.Error![]const u8 {
    const process: *const Process = @ptrCast(@alignCast(context));
    return process.minuteAgo(scratch, -ms_ahead);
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
