//! The methods of `Plan`: one purchase, seen from the month.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Plan = @import("domain/ledger/installment/plan/types.zig").Plan;
const Id = @import("domain/shared.zig").id.Id;
const Money = @import("domain/shared.zig").money.Money;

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
