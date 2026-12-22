// imports: 18
//! Adapter of the port `TransactionRepository` over the PostgreSQL pool: the generic repositories of `transaction` and
//! `transaction_split` (the Java `TransactionJDBCRepository`) read and write the transactions whose legs move accounts of
//! the current ledger. Writing one is a database transaction: the header in place, its legs deleted and written again.
const std = @import("std");
const Allocator = std.mem.Allocator;

const repositories = @import("application/ports/transaction_repository.zig");
const pg_driver = @import("commons/persistence/pooling/pg_driver.zig");
const executors = @import("commons/persistence/repository/executor.zig");
const PgExecutor = @import("commons/persistence/repository/pg_executor.zig").PgExecutor;
const Repository = @import("commons/persistence/repository/repository.zig").Repository;
const store = @import("domain/ledger/store.zig");
const model = @import("domain/ledger/transaction.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const account_table = @import("infrastructure/persistence/account_table.zig");
const ledgers = @import("infrastructure/persistence/ledger_table.zig");
const splits = @import("infrastructure/persistence/split_row_mapper.zig");
const assembler = @import("infrastructure/persistence/transaction_assembler.zig");
const headers = @import("infrastructure/persistence/transaction_row_mapper.zig");
const tables = @import("infrastructure/persistence/transaction_table.zig");

const module_name: []const u8 = "dracma.infrastructure.persistence";

pub const statements = struct {
    /// The accounts of the ledger `$1`.
    const accounts = "select " ++ account_table.id ++ " from " ++ account_table.name ++ " where " ++ account_table.ledger ++ " = $1";
    /// The legs of the ledger, by transaction and place.
    pub const legs = tables.Split.account ++ " in (" ++ accounts ++ ") order by " ++ tables.Split.transaction ++ ", " ++ tables.Split.position;
    /// The transactions with a leg in the ledger, the first written first.
    pub const transactions = tables.id ++ " in (select " ++ tables.Split.transaction ++ " from " ++ tables.Split.name ++ " where " ++
        tables.Split.account ++ " in (" ++ accounts ++ ")) order by " ++ tables.created ++ ", " ++ tables.id;
    pub const closed = "select " ++ ledgers.closed ++ " from " ++ ledgers.name ++ " where " ++ ledgers.id ++ " = $1";
    pub const drop_legs = "delete from " ++ tables.Split.name ++ " where " ++ tables.Split.transaction ++ " = $1";
};

const Headers = Repository(model.Transaction, headers);
const Splits = Repository(splits.Split, splits);

pub const PostgresTransactionRepository = struct {
    pool: *pg_driver.Pool,

    /// Valid while `self` is.
    pub fn repository(self: *PostgresTransactionRepository) repositories.TransactionRepository {
        return .{ .context = self, .load_fn = load, .closed_fn = closed, .save_fn = save, .remove_fn = remove };
    }

    // The functions below need a live server: the mappings, the SQL and the assembling are tested apart.

    // coverage: off
    fn load(context: *anyopaque, into: *store.Transactions) anyerror!void {
        const self: *PostgresTransactionRepository = @ptrCast(@alignCast(context));
        const lease = try self.pool.acquire();
        defer self.pool.release(lease);
        var executor: PgExecutor = .{ .connection = lease.object };
        var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        defer arena.deinit();
        const scratch = arena.allocator();
        const found = try (Headers{ .executor = executor.executor() }).findWhere(scratch, statements.transactions, &.{ledgers.current});
        const legs = try (Splits{ .executor = executor.executor() }).findWhere(scratch, statements.legs, &.{ledgers.current});

        const logger = @import("commons/logger.zig");
        logger.trace(module_name, "transactions loaded ({d} transactions, {d} legs)", .{ found.len, legs.len });

        const clock = @import("commons/clock.zig");
        const watch: clock.Stopwatch = .start();
        try assembler.assemble(scratch, into, found, legs);
        watch.trace(module_name, "transactions assembled", .{});
    }

    // coverage: off
    fn closed(context: *anyopaque) anyerror!?date.YearMonth {
        const self: *PostgresTransactionRepository = @ptrCast(@alignCast(context));
        const lease = try self.pool.acquire();
        defer self.pool.release(lease);
        var executor: PgExecutor = .{ .connection = lease.object };
        const cursor = try executor.executor().query(statements.closed, &.{ledgers.current});
        defer cursor.finish();
        var cell: [1]executors.Cell = undefined;
        if (!try cursor.next(&cell)) return null;
        const texts = @import("infrastructure/persistence/cell_text.zig");
        return date.monthOf(try texts.day(cell[0] orelse return null));
    }

    // coverage: off
    fn save(context: *anyopaque, transaction: model.Transaction) anyerror!void {
        const self: *PostgresTransactionRepository = @ptrCast(@alignCast(context));
        const lease = try self.pool.acquire();
        defer self.pool.release(lease);
        var executor: PgExecutor = .{ .connection = lease.object };
        const run = executor.executor();
        var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        defer arena.deinit();
        try run.exec("begin", &.{});
        written(arena.allocator(), run, transaction) catch |err| {
            run.exec("rollback", &.{}) catch {};
            return err;
        };
        try run.exec("commit", &.{});
    }

    // coverage: off
    fn remove(context: *anyopaque, id: ids.Id) anyerror!void {
        const self: *PostgresTransactionRepository = @ptrCast(@alignCast(context));
        const lease = try self.pool.acquire();
        defer self.pool.release(lease);
        var executor: PgExecutor = .{ .connection = lease.object };
        var buffer: [36]u8 = undefined;
        // The legs go with it (`on delete cascade`).
        try (Headers{ .executor = executor.executor() }).deleteById(.{ids.text(id, &buffer)});
    }
};

/// The header in place, then the legs of before out and the ones of now in.
// coverage: off
fn written(scratch: Allocator, run: executors.Executor, transaction: model.Transaction) !void {
    try (Headers{ .executor = run }).save(scratch, transaction);
    var buffer: [36]u8 = undefined;
    try run.exec(statements.drop_legs, &.{ids.text(transaction.id, &buffer)});
    const legs: Splits = .{ .executor = run };
    for (try assembler.splitsOf(scratch, transaction)) |split| try legs.insert(scratch, split);
}
