//! The statement of an account that has one, with its subaccounts, by month or year.
const std = @import("std");
const Allocator = std.mem.Allocator;

const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const periods = @import("domain/ledger/period.zig");
const model = @import("domain/ledger/transaction.zig");
const Leg = model.Leg;
const Transaction = model.Transaction;
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const money = @import("domain/shared/money.zig");
const Money = money.Money;
const refusals = @import("domain/shared/refusal.zig");
const Outcome = refusals.Outcome;

/// A transaction with the legs of the period only.
pub const Line = struct {
    tx: *const Transaction,
    legs: []const Leg,

    /// Whether all its legs of the period are.
    pub fn realized(self: Line) bool {
        for (self.legs) |leg| {
            if (!periods.isRealized(self.tx.*, leg)) return false;
        }
        return true;
    }
};

/// Borrows from the ledger: valid until it changes.
pub const Statement = struct {
    account: Id,
    first: date.Date,
    last: date.Date,
    /// Realized before the period.
    opening: Money,
    /// Planned before the period.
    pending: Money,
    lines: []const Line,

    /// What the line does to the balance of the scope.
    pub fn value(self: *const Statement, ledger: *const Ledger, line: Line) Money {
        return self.valueOf(ledger, line, false).plus(self.valueOf(ledger, line, true));
    }

    /// The part of the line that is of reversals and refunds, or of the purchase.
    pub fn valueOf(self: *const Statement, ledger: *const Ledger, line: Line, reversal: bool) Money {
        var total: Money = .zero;
        for (line.legs) |leg| {
            if (!ledger.chart.within(leg.account, self.account)) continue;
            if ((leg.kind != .purchase) == reversal) total = total.plus(periods.legEffect(ledger, leg));
        }
        return total;
    }

    pub fn increases(self: *const Statement, ledger: *const Ledger) Money {
        return self.sum(ledger, .gt);
    }

    pub fn decreases(self: *const Statement, ledger: *const Ledger) Money {
        return self.sum(ledger, .lt);
    }

    pub fn closing(self: *const Statement, ledger: *const Ledger) Money {
        return self.opening.plus(self.increases(ledger)).plus(self.decreases(ledger));
    }

    /// The values of the realized lines on one side of zero, purchase and reversal apart.
    fn sum(self: *const Statement, ledger: *const Ledger, side: std.math.Order) Money {
        var total: Money = .zero;
        for (self.lines) |line| {
            if (!line.realized()) continue;
            for ([_]bool{ false, true }) |reversal| {
                const part = self.valueOf(ledger, line, reversal);
                if (part.order(.zero) == side) total = total.plus(part);
            }
        }
        return total;
    }

    /// The accounts of the line outside the scope.
    pub fn counterparts(self: *const Statement, ledger: *const Ledger, a: Allocator, line: Line) Allocator.Error![]const Id {
        var result: std.array_hash_map.Auto(Id, void) = .empty;
        for (line.legs) |leg| {
            if (!ledger.chart.within(leg.account, self.account)) try result.put(a, leg.account, {});
        }
        return result.keys();
    }
};

pub fn month(ledger: *const Ledger, a: Allocator, account: Id, m: date.YearMonth) Allocator.Error!Outcome(Statement) {
    return build(ledger, a, account, .{ .first = date.first(m), .last = date.last(m) });
}

pub fn year(ledger: *const Ledger, a: Allocator, account: Id, y: u16) Allocator.Error!Outcome(Statement) {
    return build(ledger, a, account, .{ .first = .{ .year = y, .month = 1, .day = 1 }, .last = .{ .year = y, .month = 12, .day = 31 } });
}

fn build(ledger: *const Ledger, a: Allocator, account: Id, range: periods.Range) Allocator.Error!Outcome(Statement) {
    const found = ledger.chart.find(account);

    const kind = @import("domain/ledger/kind.zig");
    const lists = if (found) |present| kind.flags(present.type).statement else false;
    if (!lists) return .{ .refused = .rule("statement.not_allowed") };
    const opening = periods.opening(ledger, account, range.first);
    return .{ .done = .{
        .account = account,
        .first = range.first,
        .last = range.last,
        .opening = opening.realized,
        .pending = opening.planned,
        .lines = try linesOf(ledger, a, account, range),
    } };
}

/// The latest day of purchase first, then the last written.
fn linesOf(ledger: *const Ledger, a: Allocator, account: Id, range: periods.Range) Allocator.Error![]const Line {
    var result: std.ArrayList(Line) = .empty;
    for (ledger.transactions.all()) |*transaction| {
        if (!periods.touches(&ledger.chart, transaction.*, account)) continue;
        const legs = try periods.legs(a, transaction.*, range);
        if (legs.len > 0) try result.append(a, .{ .tx = transaction, .legs = legs });
    }
    std.mem.sort(Line, result.items, {}, newer);
    return result.items;
}

fn newer(context: void, a: Line, b: Line) bool {
    const queries = @import("domain/ledger/queries.zig");
    return queries.newer(context, a.tx.*, b.tx.*);
}
