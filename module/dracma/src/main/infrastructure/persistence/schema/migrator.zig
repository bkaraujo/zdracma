//! Runs the migrations a database still lacks (`plan`), each in its own transaction with its row in `app.migration`, so a
//! migration that fails leaves nothing of itself. Two processes that start at once take turns (an advisory lock of its
//! own): the second finds nothing to do. Runs as the owner of the database, who can create schemas and roles.
const std = @import("std");
const Allocator = std.mem.Allocator;

const logger = @import("commons/logger.zig");
const pg = @import("commons/persistence/driver/postgresql.zig");
const migrations = @import("infrastructure/persistence/schema/migrations.zig");
const plan = @import("infrastructure/persistence/schema/plan.zig");

const module_name: []const u8 = "dracma.infrastructure.persistence.schema";

/// Where the migrations that ran are kept; made before the first one, in the schema of the first.
pub const bootstrap =
    \\create schema if not exists app;
    \\create table if not exists app.migration (
    \\    num_version    integer     primary key,
    \\    txt_name       varchar(60) not null,
    \\    txt_checksum   char(64)    not null,
    \\    tms_applied_at timestamptz not null default now()
    \\)
;

pub const applied_statement = "select num_version, txt_checksum from app.migration order by num_version";
pub const record_statement = "insert into app.migration (num_version, txt_name, txt_checksum) values ($1, $2, $3)";

/// The key of the turn of the migrations; not the one of `claim`, so a `server` that shares the database still waits.
pub const key = "6874163303";

/// How many migrations ran now.
// coverage: off
pub fn migrate(gpa: Allocator, connection: *pg.Connection) !usize {
    logger.trace(module_name, "migrations checking ({d} known)", .{migrations.all.len});
    try connection.exec("select pg_advisory_lock($1::bigint)", &.{key});
    defer connection.exec("select pg_advisory_unlock($1::bigint)", &.{key}) catch {};
    try connection.script(bootstrap);

    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const todo = try plan.pending(try applied(arena.allocator(), connection), &migrations.all);
    for (todo) |migration| {
        try connection.exec("begin", &.{});
        run(connection, migration) catch |err| {
            connection.exec("rollback", &.{}) catch {};
            logger.@"error"(module_name, "migration {d} failed: {t}", .{ migration.version, err });
            return err;
        };
        try connection.exec("commit", &.{});
    }
    logger.debug(module_name, "migrations applied ({d})", .{todo.len});
    return todo.len;
}

// coverage: off
fn applied(arena: Allocator, connection: *pg.Connection) ![]const plan.Applied {
    var list: std.ArrayList(plan.Applied) = .empty;
    var rows = try connection.query(applied_statement, &.{});
    defer rows.finish();
    while (try rows.next()) |row| {
        const version = try std.fmt.parseInt(u32, row.text(0), 10);
        try list.append(arena, .{ .version = version, .checksum = try arena.dupe(u8, row.text(1)) });
    }
    return list.items;
}

// coverage: off
fn run(connection: *pg.Connection, migration: migrations.Migration) !void {
    logger.trace(module_name, "migration {d} running", .{migration.version});
    try connection.script(migration.script);
    var version: [10]u8 = undefined;
    const sum = migrations.checksum(migration.script);
    try connection.exec(record_statement, &.{ try std.fmt.bufPrint(&version, "{d}", .{migration.version}), migration.name, &sum });
}
