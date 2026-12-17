//! The port `TransactionRepository` over memory, for the tests: what is saved is kept and loaded again, or a failure.
const std = @import("std");

const repositories = @import("application/ports/transaction_repository.zig");
const store = @import("domain/ledger/store.zig");
const Transaction = @import("domain/ledger/transaction.zig").Transaction;
const date = @import("domain/shared/date.zig");
const Id = @import("domain/shared/id.zig").Id;

pub const MemoryTransactions = struct {
    kept: store.Transactions,
    closed_month: ?date.YearMonth = null,
    /// Every call fails.
    fail: bool = false,
    /// Only `closed` fails.
    fail_closed: bool = false,
    /// Only `save` and `remove` fail: it loads.
    fail_write: bool = false,
    loads: u32 = 0,
    saved: u32 = 0,
    removed: u32 = 0,

    pub fn init(gpa: std.mem.Allocator) MemoryTransactions {
        return .{ .kept = .init(gpa) };
    }

    pub fn deinit(self: *MemoryTransactions) void {
        self.kept.deinit();
    }

    pub fn repository(self: *MemoryTransactions) repositories.TransactionRepository {
        return .{ .context = self, .load_fn = load, .closed_fn = closed, .save_fn = save, .remove_fn = remove };
    }

    fn load(context: *anyopaque, into: *store.Transactions) anyerror!void {
        const self: *MemoryTransactions = @ptrCast(@alignCast(context));
        self.loads += 1;
        if (self.fail) return error.NoDatabase;
        for (self.kept.all()) |transaction| try into.put(transaction);
    }

    fn closed(context: *anyopaque) anyerror!?date.YearMonth {
        const self: *MemoryTransactions = @ptrCast(@alignCast(context));
        if (self.fail_closed) return error.NoDatabase;
        return self.closed_month;
    }

    fn save(context: *anyopaque, transaction: Transaction) anyerror!void {
        const self: *MemoryTransactions = @ptrCast(@alignCast(context));
        if (self.fail or self.fail_write) return error.NoDatabase;
        try self.kept.put(transaction);
        self.saved += 1;
    }

    fn remove(context: *anyopaque, id: Id) anyerror!void {
        const self: *MemoryTransactions = @ptrCast(@alignCast(context));
        if (self.fail or self.fail_write) return error.NoDatabase;
        self.kept.remove(id);
        self.removed += 1;
    }
};

/// A repository for the tests that never touch the transactions.
pub fn unused() repositories.TransactionRepository {
    return idle.repository();
}

var idle: MemoryTransactions = .{ .kept = .{ .arena = .init(std.heap.page_allocator) } };
