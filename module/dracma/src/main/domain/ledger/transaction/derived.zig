//! The methods of `Transaction`: what is derived from its legs.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const types = @import("domain/ledger/transaction/types.zig");
const Leg = types.Leg;
const Transaction = types.Transaction;
const Money = @import("domain/shared.zig").money.Money;

/// The text that stands for it: the description, or the original name.
pub fn shown(self: Transaction) []const u8 {
    return self.description orelse self.name orelse "";
}

pub fn installed(self: Transaction) bool {
    return self.installments > 1;
}

/// The day the leg counts in balances, periods, reports and closing.
pub fn effective(self: Transaction, leg: Leg) date.Date {
    if (leg.due) |due| return due;
    const installment = leg.installment orelse return self.date;
    return date.addMonths(self.date, @as(i32, installment) - 1);
}

/// What the legs of the purchase move; reversals don't make it smaller.
pub fn amount(self: Transaction) Money {
    var total: Money = .zero;
    for (self.legs) |leg| {
        if (leg.kind == .purchase and leg.direction == .incoming) total = total.plus(leg.amount);
    }
    return total;
}

/// What the reversals and refunds give back: what leaves the accounts the purchase went into.
pub fn givenBack(self: Transaction) i128 {
    var total: i128 = 0;
    for (self.legs) |leg| {
        if (leg.kind != .purchase and leg.direction == .outgoing) total += leg.amount.cents;
    }
    return total;
}

/// Whether more is given back than was paid.
pub fn overBack(self: Transaction) bool {
    return self.givenBack() > self.amount().cents;
}

/// Whether a refund doesn't say the item it gives back, the memo of the leg that leaves the item's account.
pub fn namelessRefund(self: Transaction) bool {
    for (self.legs) |leg| {
        if (leg.kind == .refund and leg.direction == .outgoing and leg.memo == null) return true;
    }
    return false;
}

/// Whether the installment (zero for what is paid at once) is reversed whole.
pub fn reversed(self: Transaction, number: u16) bool {
    for (self.legs) |leg| {
        if (leg.kind == .reversal and leg.number() == number) return true;
    }
    return false;
}

pub fn status(self: Transaction) types.Status {
    var installments = false;
    var refunds = false;
    var whole = true;
    for (self.legs) |leg| {
        switch (leg.kind) {
            .purchase => whole = whole and self.reversed(leg.number()),
            .reversal => installments = true,
            .refund => refunds = true,
        }
    }
    if (!installments) return if (refunds) .partial else .none;
    return if (whole) .whole else .partial;
}

/// The legs of one kind.
pub fn only(self: Transaction, scratch: Allocator, kind: types.LegKind) Allocator.Error![]Leg {
    var result: std.ArrayList(Leg) = .empty;
    for (self.legs) |leg| {
        if (leg.kind == kind) try result.append(scratch, leg);
    }
    return result.items;
}
