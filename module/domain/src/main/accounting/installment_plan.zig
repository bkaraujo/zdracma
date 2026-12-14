//! The purchases in installments seen from a month: the installment that counts in it and what is left after it.
const std = @import("std");
const ids = @import("id.zig");
const money = @import("money.zig");
const date = @import("date.zig");
const model = @import("accounting/transaction.zig");
const ledgers = @import("accounting/ledger.zig");
const periods = @import("accounting/period.zig");
const queries = @import("accounting/queries.zig");
const Allocator = std.mem.Allocator;
const Id = ids.Id;
const Cents = money.Cents;
const Transaction = model.Transaction;
const Ledger = ledgers.Ledger;

pub const Plan = struct {
    transaction: Transaction,
    number: u16,
    /// Zero when the installment is reversed.
    amount: Cents,
    /// Of the installments after the month, without the reversed ones.
    after: Cents,

    pub fn first(self: Plan) bool {
        return self.number == 1;
    }

    pub fn last(self: Plan) bool {
        return self.number == self.transaction.installments;
    }

    /// What the installment takes from the account it leaves.
    pub fn value(self: Plan) Cents {
        return -self.amount;
    }

    /// Each leg of the installment by its own mark.
    pub fn realized(self: Plan) bool {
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

pub const Month = struct {
    plans: []const Plan,
    /// What the installments of the month add up to.
    total: Cents = 0,
    /// What is left to pay after it.
    remaining: Cents = 0,
};

pub fn of(ledger: *const Ledger, a: Allocator, month: date.YearMonth) Allocator.Error!Month {
    var plans: std.ArrayList(Plan) = .empty;
    var total: Cents = 0;
    var remaining: Cents = 0;
    for (try queries.installed(ledger, a)) |transaction| {
        const plan = planOf(transaction, month) orelse continue;
        try plans.append(a, plan);
        total += plan.amount;
        remaining += plan.after;
    }
    return .{ .plans = plans.items, .total = total, .remaining = remaining };
}

/// Null when no installment counts in the month.
fn planOf(transaction: Transaction, month: date.YearMonth) ?Plan {
    var after: Cents = 0;
    var current: ?model.Leg = null;
    for (transaction.legs) |leg| {
        if (!enters(leg)) continue;
        const months = date.until(month, date.monthOf(transaction.effective(leg)));
        if (months == 0) current = leg;
        if (months > 0 and !transaction.reversed(leg.number())) after += leg.amount;
    }
    const found = current orelse return null;
    const amount = if (transaction.reversed(found.number())) 0 else found.amount;
    return .{ .transaction = transaction, .number = found.number(), .amount = amount, .after = after };
}

/// A leg of an installment of the purchase, into an account.
fn enters(leg: model.Leg) bool {
    return leg.kind == .purchase and leg.direction == .incoming and leg.installment != null;
}
