//! Finds the purchases in installments that count in a month, and adds them up.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const plan_types = @import("domain/ledger/installment/plan/types.zig");
const Month = plan_types.Month;
const Plan = plan_types.Plan;
const model = @import("domain/ledger/transaction/types.zig");
const Transaction = model.Transaction;
const ledgers = @import("domain/ledger/types.zig");
const Ledger = ledgers.Ledger;
const money = @import("domain/shared.zig").money;
const Money = money.Money;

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
