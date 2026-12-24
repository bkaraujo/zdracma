// imports: 15
//! Use cases of the ledger context (chart, transactions, installments, reversal, closing). Done: the closing, the chart and
//! the transactions (write, change, reverse, remove).
const std = @import("std");
const Allocator = std.mem.Allocator;

const repositories = @import("application/ports/chart_repository.zig");
const transaction_repositories = @import("application/ports/transaction_repository.zig");
const charts = @import("domain/ledger/chart.zig");
const chart_edit = @import("domain/ledger/chart_edit.zig");
const creation = @import("domain/ledger/create.zig");
const kind = @import("domain/ledger/kind.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const reversals = @import("domain/ledger/reversal.zig");
const model = @import("domain/ledger/transaction.zig");
const updates = @import("domain/ledger/update.zig");
const date = @import("domain/shared/date.zig");
const Id = @import("domain/shared/id.zig").Id;
const refusals = @import("domain/shared/refusal.zig");

/// An account of the chart as the screen lists it: `depth` is 0 for a root.
pub const ChartEntry = struct { id: Id, parent: ?Id, name: []const u8, type: kind.Type, depth: u8, inactive: bool };

/// The transactions of the ledger and the last month closed (null: open).
pub const Entries = struct { transactions: []const model.Transaction, closed: ?date.YearMonth };

pub const LedgerUseCase = struct {
    ledger: *ledgers.Ledger,
    charts: repositories.ChartRepository,
    transactions: transaction_repositories.TransactionRepository,

    /// Closing another month moves the limit; null reopens.
    pub fn close(self: LedgerUseCase, period: ?date.YearMonth) void {
        self.ledger.close(period);
    }

    /// Replaces the chart of the ledger with the one the repository keeps.
    pub fn loadChart(self: LedgerUseCase, gpa: Allocator) !void {
        const loaded = try self.charts.load(gpa);
        self.ledger.chart.deinit();
        self.ledger.chart = loaded;
    }

    /// Replaces the chart, the transactions and the month closed with what the repositories keep.
    pub fn loadLedger(self: LedgerUseCase, gpa: Allocator) !void {
        try self.loadChart(gpa);

        const store = @import("domain/ledger/store.zig");
        var fresh: store.Transactions = .init(gpa);
        errdefer fresh.deinit();
        try self.transactions.load(&fresh);
        const closed = try self.transactions.closed();
        self.ledger.transactions.deinit();
        self.ledger.transactions = fresh;
        self.ledger.closed = closed;
    }

    /// Borrowed from the ledger: valid until it changes. Works on the ledger loaded by `loadLedger`, as the writes below.
    pub fn listing(self: LedgerUseCase) Entries {
        return .{ .transactions = self.ledger.transactions.all(), .closed = self.ledger.closed };
    }

    /// A new transaction (a plan of installments, when the spec has one), if the rules accept it.
    pub fn createTransaction(self: LedgerUseCase, scratch: Allocator, spec: creation.CreateSpec) !?refusals.Refusal {
        return self.keep(try creation.create(self.ledger, scratch, spec));
    }

    pub fn changeTransaction(self: LedgerUseCase, scratch: Allocator, spec: updates.UpdateSpec) !?refusals.Refusal {
        return self.keep(try updates.update(self.ledger, scratch, spec));
    }

    /// The reversals and refunds of a transaction, as `reversal.zig` decides.
    pub fn reverseTransaction(self: LedgerUseCase, scratch: Allocator, spec: reversals.ReverseSpec) !?refusals.Refusal {
        return self.keep(try reversals.reverse(self.ledger, scratch, spec));
    }

    pub fn removeTransaction(self: LedgerUseCase, id: Id) !?refusals.Refusal {
        switch (creation.delete(self.ledger, id)) {
            .refused => |refused| return refused,
            .done => {},
        }
        try self.transactions.remove(id);
        self.ledger.transactions.remove(id);
        return null;
    }

    /// Written where it is kept first: a storage that fails leaves the ledger as it was.
    fn keep(self: LedgerUseCase, outcome: refusals.Outcome(model.Transaction)) !?refusals.Refusal {
        const transaction = switch (outcome) {
            .refused => |refused| return refused,
            .done => |found| found,
        };
        try self.transactions.save(transaction);
        try self.ledger.transactions.put(transaction);
        return null;
    }

    /// A new account, if the rules of the chart accept it; the refusal otherwise. Works on the chart loaded by `loadChart`.
    pub fn create(self: LedgerUseCase, scratch: Allocator, spec: chart_edit.CreateSpec) !?refusals.Refusal {
        return self.written(try chart_edit.create(&self.ledger.chart, scratch, spec));
    }

    /// The days of a card the spec does not give stay as they were.
    pub fn change(self: LedgerUseCase, scratch: Allocator, spec: chart_edit.UpdateSpec) !?refusals.Refusal {
        var kept = spec;
        if (self.ledger.chart.find(spec.id)) |stored| {
            kept.closing_day = spec.closing_day orelse stored.closing_day;
            kept.due_day = spec.due_day orelse stored.due_day;
        }
        return self.written(try chart_edit.update(&self.ledger.chart, scratch, kept));
    }

    /// Inactivates (or activates) the account.
    pub fn freeze(self: LedgerUseCase, id: Id, inactive: bool) !?refusals.Refusal {
        const done = switch (chart_edit.inactivate(&self.ledger.chart, id, inactive)) {
            .refused => |refused| return refused,
            .done => |found| found,
        };
        var account = self.ledger.chart.get(done.id).*;
        account.inactive = done.inactive;
        return self.written(.{ .done = account });
    }

    /// Excludes the account with its subaccounts, from the deepest up; an account that anything points at stays.
    pub fn remove(self: LedgerUseCase, scratch: Allocator, id: Id) !?refusals.Refusal {
        const removals = @import("domain/ledger/removal.zig");
        switch (removals.delete(self.ledger, .{ .account = id })) {
            .refused => |refused| return refused,
            .done => {},
        }
        const subtree = try self.ledger.chart.subtree(scratch, id);
        var in_use: u64 = 0;
        for (subtree) |each| in_use += try self.charts.uses(each);
        if (in_use > 0) return refusals.Refusal.rule("account.in_use").with("count", .{ .plain = @intCast(in_use) });
        var left = subtree.len;
        while (left > 0) : (left -= 1) {
            try self.charts.remove(subtree[left - 1]);
            self.ledger.chart.remove(subtree[left - 1]);
        }
        return null;
    }

    fn written(self: LedgerUseCase, outcome: refusals.Outcome(charts.Account)) !?refusals.Refusal {
        const account = switch (outcome) {
            .refused => |refused| return refused,
            .done => |found| found,
        };
        try self.ledger.chart.put(account);
        try self.charts.save(self.ledger.chart.get(account.id).*);
        return null;
    }

    /// The accounts in the order of the screen: each root followed by its descendants, in depth. The result lives in `scratch`.
    pub fn chart(self: LedgerUseCase, scratch: Allocator) ![]const ChartEntry {
        const tree = &self.ledger.chart;
        const order = try tree.ordered(scratch, try tree.rootIds(scratch));
        const entries = try scratch.alloc(ChartEntry, order.len);
        for (entries, order) |*entry, id| {
            const account = tree.get(id);
            const name = try scratch.dupe(u8, account.name);
            entry.* = .{
                .id = id,
                .parent = account.parent,
                .name = name,
                .type = account.type,
                .depth = depthOf(tree, account),
                .inactive = account.inactive,
            };
        }
        return entries;
    }
};

fn depthOf(tree: *const charts.Chart, account: *const charts.Account) u8 {
    var depth: u8 = 0;
    var up = tree.parentOf(account);
    while (up) |parent| : (up = tree.parentOf(parent)) depth +|= 1;
    return depth;
}
