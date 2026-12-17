//! The legs of a period, what a leg does to a balance, and what a scope of accounts held before a day.
const std = @import("std");
const Allocator = std.mem.Allocator;

const charts = @import("domain/ledger/chart.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const model = @import("domain/ledger/transaction.zig");
const Leg = model.Leg;
const Transaction = model.Transaction;
const date = @import("domain/shared/date.zig");
const Date = date.Date;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const money = @import("domain/shared/money.zig");
const Money = money.Money;

pub const Range = struct {
    first: Date,
    last: Date,

    pub fn contains(self: Range, day: Date) bool {
        return date.order(day, self.first) != .lt and date.order(day, self.last) != .gt;
    }
};

pub const Balances = struct { realized: Money = .zero, planned: Money = .zero };

/// What `net`, incoming less outgoing, does to the balance of `account`: inverted in income and equity.
pub fn effect(ledger: *const Ledger, account: Id, net: Money) Money {
    const found = ledger.chart.get(account);

    const kind = @import("domain/ledger/kind.zig");
    return if (kind.flags(ledger.chart.accounting(found)).reversed) net.negated() else net;
}

pub fn legEffect(ledger: *const Ledger, leg: Leg) Money {
    return effect(ledger, leg.account, if (leg.direction == .incoming) leg.amount else leg.amount.negated());
}

/// A written leg has its mark; one without follows the transaction.
pub fn isRealized(transaction: Transaction, leg: Leg) bool {
    return leg.realized orelse transaction.realized;
}

/// The legs of `transaction` that count in `range`.
pub fn legs(scratch: Allocator, transaction: Transaction, range: Range) Allocator.Error![]const Leg {
    var result: std.ArrayList(Leg) = .empty;
    for (transaction.legs) |leg| {
        if (range.contains(transaction.effective(leg))) try result.append(scratch, leg);
    }
    return result.items;
}

/// Whether some leg, of any day, is of `scope` or of its subaccounts.
pub fn touches(chart: *const charts.Chart, transaction: Transaction, scope: Id) bool {
    for (transaction.legs) |leg| {
        if (chart.within(leg.account, scope)) return true;
    }
    return false;
}

/// What the legs of `scope` with an effective day before `day` add up to.
pub fn opening(ledger: *const Ledger, scope: Id, day: Date) Balances {
    var result: Balances = .{};
    for (ledger.transactions.all()) |transaction| {
        for (transaction.legs) |leg| {
            if (!heldBefore(ledger, transaction, leg, scope, day)) continue;
            const total = if (isRealized(transaction, leg)) &result.realized else &result.planned;
            total.* = total.plus(legEffect(ledger, leg));
        }
    }
    return result;
}

fn heldBefore(ledger: *const Ledger, transaction: Transaction, leg: Leg, scope: Id, day: Date) bool {
    return ledger.chart.within(leg.account, scope) and date.order(transaction.effective(leg), day) == .lt;
}
