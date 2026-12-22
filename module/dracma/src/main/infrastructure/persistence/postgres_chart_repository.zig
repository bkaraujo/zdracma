// imports: 13
//! Adapter of the port `ChartRepository` over the PostgreSQL pool: the generic repository of `account` (the Java
//! `AccountJDBCRepository`) reads and writes the accounts of the current ledger, and the assembler hangs them into the chart.
//! A repository opens no transaction: each write is one statement.
const std = @import("std");
const Allocator = std.mem.Allocator;

const repositories = @import("application/ports/chart_repository.zig");
const pg_driver = @import("commons/persistence/pooling/pg_driver.zig");
const PgExecutor = @import("commons/persistence/repository/pg_executor.zig").PgExecutor;
const Repository = @import("commons/persistence/repository/repository.zig").Repository;
const charts = @import("domain/ledger/chart.zig");
const ids = @import("domain/shared/id.zig");
const mapper = @import("infrastructure/persistence/account_row_mapper.zig");
const account_table = @import("infrastructure/persistence/account_table.zig");

const module_name: []const u8 = "dracma.infrastructure.persistence";

/// The accounts of the ledger, in the order of first write.
const of_ledger = account_table.ledger ++ " = $1 order by " ++ account_table.sequence;

const Accounts = Repository(charts.Account, mapper);

pub const PostgresChartRepository = struct {
    pool: *pg_driver.Pool,

    /// Valid while `self` is.
    pub fn repository(self: *PostgresChartRepository) repositories.ChartRepository {
        return .{ .context = self, .load_fn = load, .save_fn = save, .remove_fn = remove, .uses_fn = uses };
    }

    // The five functions below need a live server: the mapping, the SQL and the assembling are tested apart.

    // coverage: off
    fn load(context: *anyopaque, gpa: Allocator) anyerror!charts.Chart {
        const self: *PostgresChartRepository = @ptrCast(@alignCast(context));
        const lease = try self.pool.acquire();
        defer self.pool.release(lease);
        var executor: PgExecutor = .{ .connection = lease.object };
        const accounts: Accounts = .{ .executor = executor.executor() };

        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();

        const ledgers = @import("infrastructure/persistence/ledger_table.zig");
        const found = try accounts.findWhere(arena.allocator(), of_ledger, &.{ledgers.current});

        const logger = @import("commons/logger.zig");
        logger.trace(module_name, "chart loaded ({d} accounts)", .{found.len});

        const assemblers = @import("infrastructure/persistence/chart_assembler.zig");
        return assemblers.assemble(gpa, found);
    }

    // coverage: off
    fn save(context: *anyopaque, account: charts.Account) anyerror!void {
        const self: *PostgresChartRepository = @ptrCast(@alignCast(context));
        const lease = try self.pool.acquire();
        defer self.pool.release(lease);
        var executor: PgExecutor = .{ .connection = lease.object };
        var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
        defer arena.deinit();
        const accounts: Accounts = .{ .executor = executor.executor() };
        try accounts.save(arena.allocator(), account);
    }

    // coverage: off
    fn remove(context: *anyopaque, id: ids.Id) anyerror!void {
        const self: *PostgresChartRepository = @ptrCast(@alignCast(context));
        const lease = try self.pool.acquire();
        defer self.pool.release(lease);
        var executor: PgExecutor = .{ .connection = lease.object };
        var buffer: [36]u8 = undefined;
        const accounts: Accounts = .{ .executor = executor.executor() };
        try accounts.deleteById(.{ids.text(id, &buffer)});
    }

    // coverage: off
    fn uses(context: *anyopaque, id: ids.Id) anyerror!u64 {
        const self: *PostgresChartRepository = @ptrCast(@alignCast(context));
        const lease = try self.pool.acquire();
        defer self.pool.release(lease);
        var executor: PgExecutor = .{ .connection = lease.object };

        const usage = @import("infrastructure/persistence/account_usage.zig");
        return usage.count(executor.executor(), id);
    }
};
