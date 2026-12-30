// coverage: off
//! Adapters of the port `TotalsKeeper`: the totals by month (`finance.account_month`) taken again from the legs, by the
//! same view as the writes (`finance.account_month_sum`), and only the rows that differ are changed. One transaction per
//! ledger, which holds its row, as a write does: no write of that ledger crosses it. The version stays, since no
//! transaction changed; when a sum was corrected, the row is written all the same, so that a write of the server that
//! was waiting with an older snapshot is refused as a conflict instead of clashing with the new sums.
//! Needs a live server: tested in `test/database.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const TotalsKeeper = @import("application/ports/totals_keeper.zig").TotalsKeeper;
const pg = @import("commons/persistence/driver/postgresql.zig");
const Pool = @import("commons/persistence/pooling/pg_driver.zig").Pool;
const Recount = @import("domain/admin/totals.zig").Recount;
const Directory = @import("infrastructure/persistence/postgres_access_directory.zig").PostgresAccessDirectory;

/// The SQL of a recount, the same for both adapters; `$1` is the ledger.
pub const sql = struct {
    pub const ledgers = "select id_ledger from finance.ledger order by id_ledger";
    /// No row for a ledger that is gone, or that the user only reads (the policies hold the lock as they do an update).
    pub const lock = "select id_ledger from finance.ledger where id_ledger = $1 for update";
    /// How many rows were wrong: too many, missing or of another value.
    pub const correct =
        \\with summed as materialized (
        \\    select * from finance.account_month_sum where cod_ledger = $1
        \\), gone as (
        \\    delete from finance.account_month m where m.cod_ledger = $1 and not exists (
        \\        select from summed s where s.cod_account = m.cod_account and s.dat_month = m.dat_month)
        \\    returning 1
        \\), kept as (
        \\    insert into finance.account_month as m (cod_ledger, cod_account, dat_month, dec_incoming, dec_outgoing,
        \\        dec_planned_incoming, dec_planned_outgoing, dec_installments, dec_balance, dec_balance_planned)
        \\    select cod_ledger, cod_account, dat_month, dec_incoming, dec_outgoing,
        \\        dec_planned_incoming, dec_planned_outgoing, dec_installments, dec_balance, dec_balance_planned from summed
        \\    on conflict (cod_ledger, cod_account, dat_month)
        \\    do update set dec_incoming = excluded.dec_incoming, dec_outgoing = excluded.dec_outgoing,
        \\        dec_planned_incoming = excluded.dec_planned_incoming, dec_planned_outgoing = excluded.dec_planned_outgoing,
        \\        dec_installments = excluded.dec_installments, dec_balance = excluded.dec_balance,
        \\        dec_balance_planned = excluded.dec_balance_planned
        \\    where m is distinct from excluded
        \\    returning 1
        \\)
        \\select (select count(*) from gone) + (select count(*) from kept)
    ;
    pub const touch = "update finance.ledger set num_version = num_version where id_ledger = $1";
};

/// The server: every ledger, each on a connection of the pool given back before the next.
pub const ServerTotals = struct {
    pool: *Pool,

    pub fn keeper(self: *ServerTotals) TotalsKeeper {
        return .{ .context = self, .recount_fn = recount };
    }

    fn recount(context: *anyopaque, scratch: Allocator) anyerror!Recount {
        const self: *ServerTotals = @ptrCast(@alignCast(context));
        const keys = keys: {
            const lease = try self.pool.acquire();
            errdefer self.pool.discard(lease);
            const found = try listed(scratch, lease.object);
            self.pool.release(lease);
            break :keys found;
        };
        var out: Recount = .{};
        for (keys) |key| {
            const lease = try self.pool.acquire();
            // Closed, the connection takes its transaction with it.
            errdefer self.pool.discard(lease);
            try corrected(scratch, lease.object, key, &out);
            self.pool.release(lease);
        }
        return out;
    }
};

/// The standalone mode: on the session of the user, so the policies say which ledgers.
pub const SessionTotals = struct {
    directory: *Directory,

    pub fn keeper(self: *SessionTotals) TotalsKeeper {
        return .{ .context = self, .recount_fn = recount };
    }

    fn recount(context: *anyopaque, scratch: Allocator) anyerror!Recount {
        const self: *SessionTotals = @ptrCast(@alignCast(context));
        const conn = try self.directory.connection();
        var out: Recount = .{};
        for (try listed(scratch, conn)) |key| {
            if (self.directory.holder) |holder| if (!holder.confirm()) return error.Unclaimed;
            corrected(scratch, conn, key, &out) catch |err| {
                conn.exec("rollback", &.{}) catch {};
                return err;
            };
        }
        return out;
    }
};

fn listed(scratch: Allocator, conn: *pg.Connection) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var answered = try conn.query(sql.ledgers, &.{});
    defer answered.finish();
    while (try answered.next()) |row| try out.append(scratch, try scratch.dupe(u8, row.text(0)));
    return out.items;
}

/// One ledger, counted in `out` once it is committed. In `read committed`, what follows the lock sees all that was
/// written before it.
fn corrected(scratch: Allocator, conn: *pg.Connection, key: []const u8, out: *Recount) !void {
    try conn.exec("begin isolation level read committed", &.{});

    const reading = @import("infrastructure/persistence/finance_reading.zig");
    if (try reading.first(scratch, conn, sql.lock, &.{key}) == null) return conn.exec("rollback", &.{});
    const counted = try reading.first(scratch, conn, sql.correct, &.{key}) orelse return error.BadRow;
    const fixed = try std.fmt.parseInt(u32, counted, 10);
    if (fixed > 0) try conn.exec(sql.touch, &.{key});
    try conn.exec("commit", &.{});
    out.ledgers += 1;
    out.fixed += fixed;
}
