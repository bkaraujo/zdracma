//! The statement of an account that has one, with its subaccounts, by month or year; or of several such accounts at
//! once (`scope`), each leg counted once even when an account and one of its subaccounts are both in it.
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

/// Which lines the figures count: the realized, all, or the planned.
pub const Show = enum {
    realized,
    both,
    planned,

    pub fn counts(self: Show, line: Line) bool {
        return switch (self) {
            .realized => line.realized(),
            .both => true,
            .planned => !line.realized(),
        };
    }
};

/// Saldo inicial, entradas and saídas of what a `Show` counts; the opening has the planned before the period unless it
/// counts only the realized.
pub const Figures = struct {
    opening: Money,
    increases: Money = .zero,
    decreases: Money = .zero,

    pub fn closing(self: Figures) Money {
        return self.opening.plus(self.increases).plus(self.decreases);
    }
};

/// Borrows from the ledger: valid until it changes.
pub const Statement = struct {
    /// The first account of the scope.
    account: Id,
    /// The accounts whose legs count, with their subaccounts.
    scope: []const Id,
    /// The accounts of the scope, with their subaccounts, found once.
    members: periods.Members,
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
            if (!self.holds(ledger, leg.account)) continue;
            if ((leg.kind != .purchase) == reversal) total = total.plus(periods.legEffect(ledger, leg));
        }
        return total;
    }

    /// Whether `account` is one of the scope or under one.
    pub fn holds(self: *const Statement, ledger: *const Ledger, account: Id) bool {
        _ = ledger;
        return self.members.contains(account);
    }

    pub fn increases(self: *const Statement, ledger: *const Ledger) Money {
        return self.figures(ledger, .realized).increases;
    }

    pub fn decreases(self: *const Statement, ledger: *const Ledger) Money {
        return self.figures(ledger, .realized).decreases;
    }

    pub fn closing(self: *const Statement, ledger: *const Ledger) Money {
        return self.figures(ledger, .realized).closing();
    }

    /// The values of the lines `show` counts on each side of zero, purchase and reversal apart.
    pub fn figures(self: *const Statement, ledger: *const Ledger, show: Show) Figures {
        var result: Figures = .{ .opening = if (show == .realized) self.opening else self.opening.plus(self.pending) };
        for (self.lines) |line| {
            if (!show.counts(line)) continue;
            for ([_]bool{ false, true }) |reversal| {
                const part = self.valueOf(ledger, line, reversal);
                switch (part.order(.zero)) {
                    .gt => result.increases = result.increases.plus(part),
                    .lt => result.decreases = result.decreases.plus(part),
                    .eq => {},
                }
            }
        }
        return result;
    }

    /// The accounts of the line outside the scope.
    pub fn counterparts(self: *const Statement, ledger: *const Ledger, a: Allocator, line: Line) Allocator.Error![]const Id {
        var result: std.array_hash_map.Auto(Id, void) = .empty;
        for (line.legs) |leg| {
            if (!self.holds(ledger, leg.account)) try result.put(a, leg.account, {});
        }
        return result.keys();
    }

    /// The accounts of the scope the line moves, in the order of its legs.
    pub fn touched(self: *const Statement, ledger: *const Ledger, a: Allocator, line: Line) Allocator.Error![]const Id {
        var result: std.array_hash_map.Auto(Id, void) = .empty;
        for (line.legs) |leg| {
            if (self.holds(ledger, leg.account)) try result.put(a, leg.account, {});
        }
        return result.keys();
    }
};

pub fn month(ledger: *const Ledger, a: Allocator, account: Id, m: date.YearMonth) Allocator.Error!Outcome(Statement) {
    return build(ledger, a, try a.dupe(Id, &.{account}), .{ .first = date.first(m), .last = date.last(m) });
}

pub fn year(ledger: *const Ledger, a: Allocator, account: Id, y: u16) Allocator.Error!Outcome(Statement) {
    const range: periods.Range = .{ .first = .{ .year = y, .month = 1, .day = 1 }, .last = .{ .year = y, .month = 12, .day = 31 } };
    return build(ledger, a, try a.dupe(Id, &.{account}), range);
}

/// The month of every account of `scope` together; refused when one has no statement, or there is none.
pub fn scoped(ledger: *const Ledger, a: Allocator, scope: []const Id, m: date.YearMonth) Allocator.Error!Outcome(Statement) {
    return build(ledger, a, try a.dupe(Id, scope), .{ .first = date.first(m), .last = date.last(m) });
}

fn build(ledger: *const Ledger, a: Allocator, scope: []const Id, range: periods.Range) Allocator.Error!Outcome(Statement) {
    if (scope.len == 0) return .{ .refused = .rule("statement.not_allowed") };
    for (scope) |account| {
        const found = ledger.chart.find(account);

        const kind = @import("domain/ledger/kind.zig");
        const lists = if (found) |present| kind.flags(present.type).statement else false;
        if (!lists) return .{ .refused = .rule("statement.not_allowed") };
    }
    const members = try periods.membersOf(a, &ledger.chart, scope);
    const opening = periods.openingOf(ledger, &members, range.first);
    return .{ .done = .{
        .account = scope[0],
        .scope = scope,
        .members = members,
        .first = range.first,
        .last = range.last,
        .opening = opening.realized,
        .pending = opening.planned,
        .lines = try linesOf(ledger, a, &members, range),
    } };
}

/// The latest day of purchase first, then the last written.
fn linesOf(ledger: *const Ledger, a: Allocator, members: *const periods.Members, range: periods.Range) Allocator.Error![]const Line {
    var result: std.ArrayList(Line) = .empty;
    for (ledger.transactions.all()) |*transaction| {
        if (!touchesAny(transaction.*, members)) continue;
        const legs = try periods.legs(a, transaction.*, range);
        if (legs.len > 0) try result.append(a, .{ .tx = transaction, .legs = legs });
    }
    std.mem.sort(Line, result.items, {}, newer);
    return result.items;
}

fn touchesAny(transaction: Transaction, members: *const periods.Members) bool {
    for (transaction.legs) |leg| {
        if (members.contains(leg.account)) return true;
    }
    return false;
}

fn newer(context: void, a: Line, b: Line) bool {
    const queries = @import("domain/ledger/queries.zig");
    return queries.newer(context, a.tx.*, b.tx.*);
}
