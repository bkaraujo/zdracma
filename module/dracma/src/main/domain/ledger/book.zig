//! The methods of `Ledger`: how it begins and ends, and the month it is closed up to.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const Ledger = @import("domain/ledger/types.zig").Ledger;
const Id = @import("domain/shared.zig").id.Id;

pub fn init(gpa: Allocator, id: Id, roots: [5]Id) Allocator.Error!Ledger {
    const Chart = @import("domain/ledger/chart/types.zig").Chart;
    const chart: Chart = try .init(gpa, roots);

    const Transactions = @import("domain/ledger/transaction/types.zig").Transactions;
    const transactions: Transactions = .init(gpa);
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
