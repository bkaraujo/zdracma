//! The root of everything of one owner.
const std = @import("std");
const Allocator = std.mem.Allocator;

const budgets = @import("domain/budget/budget.zig");
const rules = @import("domain/importing/rule.zig");
const charts = @import("domain/ledger/chart.zig");
const store = @import("domain/ledger/store.zig");
const projects = @import("domain/projects/store.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const Money = @import("domain/shared/money.zig").Money;

/// What went into and out of an account in a month, its own legs only, the realized or the planned.
pub const MonthTotal = struct { account: Id, month: date.YearMonth, realized: bool, incoming: Money, outgoing: Money };

pub const Ledger = struct {
    id: Id,
    chart: charts.Chart,
    transactions: store.Transactions,
    budgets: budgets.Budgets,
    projects: projects.Projects,
    rules: rules.Rules,
    /// The last month closed.
    closed: ?date.YearMonth = null,
    /// What the storage already added up, in a ledger read only for a report by month (`sums.flows`): its `transactions`
    /// are then only those the report lists. None in any other, whose legs are added up. Not owned.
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
