//! The root of everything of one owner.
const std = @import("std");
const Allocator = std.mem.Allocator;

const budgets = @import("domain/budget/budget.zig");
const rules = @import("domain/importing/rule.zig");
const charts = @import("domain/ledger/chart.zig");
const store = @import("domain/ledger/store.zig");
const projects = @import("domain/projects/store.zig");
const Money = @import("domain/shared.zig").money.Money;
const date = @import("domain/shared.zig").date;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// What an account moved in a month and held at the end of it, its own legs only, as the storage keeps it.
pub const MonthTotal = struct {
    account: Id,
    month: date.YearMonth,
    /// The realized.
    incoming: Money = .zero,
    outgoing: Money = .zero,
    /// What is only planned.
    planned_incoming: Money = .zero,
    planned_outgoing: Money = .zero,
    /// What the installments of purchases bring into it, the reversed ones aside.
    installments: Money = .zero,
    /// Incoming less outgoing since the first month: the realized, and with the planned.
    balance: Money = .zero,
    balance_planned: Money = .zero,
};

/// A ledger in memory. Owns all it has but `totals`.
pub const Ledger = struct {
    id: Id,
    chart: charts.Chart,
    transactions: store.Transactions,
    budgets: budgets.Budgets,
    projects: projects.Projects,
    rules: rules.Rules,
    /// The last month closed.
    closed: ?date.YearMonth = null,
    /// What the storage already added up, in a ledger read only for what a screen shows: the months the screen is of, and
    /// of each account the last one before them, for what it held as they begin. Its `transactions` are then only those
    /// the screen lists. None in any other, whose legs are added up. Not owned.
    totals: ?[]const MonthTotal = null,

    pub fn init(gpa: Allocator, id: Id, roots: [5]Id) Allocator.Error!Ledger {
        const chart: charts.Chart = try .init(gpa, roots);
        const transactions: store.Transactions = .init(gpa);
        return .{ .id = id, .chart = chart, .transactions = transactions, .budgets = .init(gpa), .projects = .init(gpa), .rules = .init(gpa) };
    }

    pub fn deinit(self: *Ledger) void {
        self.chart.deinit();
        self.transactions.deinit();
        self.budgets.deinit();
        self.projects.deinit();
        self.rules.deinit();
    }

    /// Closing another month moves the limit; null reopens.
    pub fn close(self: *Ledger, period: ?date.YearMonth) void {
        self.closed = period;
    }

    /// Whether `day` is up to the end of the month closed.
    pub fn isClosed(self: *const Ledger, day: date.Date) bool {
        const month = self.closed orelse return false;
        return date.order(day, date.last(month)) != .gt;
    }
};
