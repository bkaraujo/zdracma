//! The types of `installment/plan`. The methods of `Plan` are in `single.zig`.
const single = @import("domain/ledger/installment/plan/single.zig");
const Transaction = @import("domain/ledger/transaction/types.zig").Transaction;
const Money = @import("domain/shared.zig").money.Money;

/// A purchase in installments as the month sees it.
pub const Plan = struct {
    transaction: Transaction,
    /// The last installment of the month: more than one may count in it, as when some are paid ahead.
    number: u16,
    /// What the installments of the month move, each with all its legs, without the reversed ones.
    amount: Money,
    /// Of the installments after the month, without the reversed ones.
    after: Money,

    pub const first = single.first;
    pub const last = single.last;
    pub const value = single.value;
    pub const realized = single.realized;
    pub const counterparts = single.counterparts;
};

/// The purchases with an installment that counts in a month, and their sums.
pub const Month = struct {
    plans: []const Plan,
    /// What the installments of the month add up to.
    total: Money = .zero,
    /// What is left to pay after it.
    remaining: Money = .zero,
};
