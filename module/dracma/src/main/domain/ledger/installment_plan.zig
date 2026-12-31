//! The purchases in installments seen from a month: the installment that counts in it and what is left after it.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const model = @import("domain/ledger/transaction/types.zig");
const Transaction = model.Transaction;
const ledgers = @import("domain/ledger/types.zig");
const Ledger = ledgers.Ledger;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const Money = money.Money;

/// A purchase in installments as the month sees it.
pub const Plan = struct {
    transaction: Transaction,
    /// The last installment of the month: more than one may count in it, as when some are paid ahead.
    number: u16,
    /// What the installments of the month move, each with all its legs, without the reversed ones.
    amount: Money,
    /// Of the installments after the month, without the reversed ones.
    after: Money,

    pub fn first(self: Plan) bool {
        return self.number == 1;
    }

    pub fn last(self: Plan) bool {
        return self.number == self.transaction.installments;
    }

    /// What the installment takes from the account it leaves.
    pub fn value(self: Plan) Money {
        return self.amount.negated();
    }

    /// Each leg of the installment by its own mark.
    pub fn realized(self: Plan) bool {
        const periods = @import("domain/ledger/period.zig");
        for (self.transaction.legs) |leg| {
            if (leg.number() == self.number and !periods.isRealized(self.transaction, leg)) return false;
        }
        return true;
    }

    /// The accounts the installment enters.
    pub fn counterparts(self: Plan, a: Allocator) Allocator.Error![]const Id {
        var result: std.array_hash_map.Auto(Id, void) = .empty;
        for (self.transaction.legs) |leg| {
            if (leg.kind == .purchase and leg.direction == .incoming and leg.number() == self.number) {
                try result.put(a, leg.account, {});
            }
        }
        return result.keys();
    }
};

/// The purchases with an installment that counts in a month, and their sums.
pub const Month = struct {
    plans: []const Plan,
    /// What the installments of the month add up to.
    total: Money = .zero,
    /// What is left to pay after it.
    remaining: Money = .zero,
};

pub fn of(ledger: *const Ledger, a: Allocator, month: date.YearMonth) Allocator.Error!Month {
    var plans: std.ArrayList(Plan) = .empty;
    var total: Money = .zero;
    var remaining: Money = .zero;

    const queries = @import("domain/ledger/transaction/queries.zig");
    for (try queries.installed(ledger, a)) |transaction| {
        const plan = planOf(transaction, month) orelse continue;
        try plans.append(a, plan);
        total = total.plus(plan.amount);
        remaining = remaining.plus(plan.after);
    }
    return .{ .plans = plans.items, .total = total, .remaining = remaining };
}

/// Null when no installment counts in the month.
fn planOf(transaction: Transaction, month: date.YearMonth) ?Plan {
    var after: Money = .zero;
    var amount: Money = .zero;
    var current: ?model.Leg = null;
    for (transaction.legs) |leg| {
        if (!enters(leg)) continue;
        const months = date.until(month, date.monthOf(transaction.effective(leg)));
        if (months == 0) current = leg;
        if (months < 0 or transaction.reversed(leg.number())) continue;
        if (months == 0) amount = amount.plus(leg.amount) else after = after.plus(leg.amount);
    }
    const found = current orelse return null;
    return .{ .transaction = transaction, .number = found.number(), .amount = amount, .after = after };
}

/// A leg of an installment of the purchase, into an account.
fn enters(leg: model.Leg) bool {
    return leg.kind == .purchase and leg.direction == .incoming and leg.installment != null;
}

/// `Month.total` from the totals by month of the accounts (`Ledger.totals`), without the purchases.
pub fn totalOf(totals: []const ledgers.MonthTotal, month: date.YearMonth) Money {
    var result: Money = .zero;
    for (totals) |total| {
        if (date.until(total.month, month) == 0) result = result.plus(total.installments);
    }
    return result;
}
