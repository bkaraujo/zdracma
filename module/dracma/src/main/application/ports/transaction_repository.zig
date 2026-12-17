//! Driven port: where the transactions of the owner, with their legs, are kept. The adapter (a database, memory) is given
//! by whoever builds the application.
const store = @import("domain/ledger/store.zig");
const Transaction = @import("domain/ledger/transaction.zig").Transaction;
const date = @import("domain/shared/date.zig");
const Id = @import("domain/shared/id.zig").Id;

pub const LoadFn = *const fn (context: *anyopaque, into: *store.Transactions) anyerror!void;
pub const ClosedFn = *const fn (context: *anyopaque) anyerror!?date.YearMonth;
pub const SaveFn = *const fn (context: *anyopaque, transaction: Transaction) anyerror!void;
pub const RemoveFn = *const fn (context: *anyopaque, id: Id) anyerror!void;

pub const TransactionRepository = struct {
    context: *anyopaque,
    load_fn: LoadFn,
    closed_fn: ClosedFn,
    save_fn: SaveFn,
    remove_fn: RemoveFn,

    /// Puts every transaction kept now into `into`, the first written first.
    pub fn load(self: TransactionRepository, into: *store.Transactions) !void {
        return self.load_fn(self.context, into);
    }

    /// The last month closed; null when the ledger is open.
    pub fn closed(self: TransactionRepository) !?date.YearMonth {
        return self.closed_fn(self.context);
    }

    /// Writes the transaction with all its legs: new, or in place of the one of the same id.
    pub fn save(self: TransactionRepository, transaction: Transaction) !void {
        return self.save_fn(self.context, transaction);
    }

    /// With its legs.
    pub fn remove(self: TransactionRepository, id: Id) !void {
        return self.remove_fn(self.context, id);
    }
};
