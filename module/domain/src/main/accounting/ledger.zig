//! The root of everything of one owner.
const std = @import("std");
const Allocator = std.mem.Allocator;

const charts = @import("accounting/chart.zig");
const store = @import("accounting/store.zig");
const budgets = @import("budget/budget.zig");
const date = @import("date.zig");
const ids = @import("id.zig");
const Id = ids.Id;
const rules = @import("importing/rule.zig");
const projects = @import("project/store.zig");

pub const Ledger = struct {
    id: Id,
    chart: charts.Chart,
    transactions: store.Transactions,
    budgets: budgets.Budgets,
    projects: projects.Projects,
    rules: rules.Rules,
    /// The last month closed.
    closed: ?date.YearMonth = null,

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
