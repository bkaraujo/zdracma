//! The type of `ledger/installment` and the limit of how many there are. The functions are in `purchase.zig`.
const Limit = @import("domain/shared.zig").limit.Limit;
const Money = @import("domain/shared.zig").money.Money;
const ids = @import("domain/shared.zig").id;

/// How many installments a purchase may have; paid at once is none of them.
pub const installment_count = Limit.of(.{ .id = "transaction.installments", .min = 2, .max = 999 });
pub const max = installment_count.max;

/// What `legs` shares: `amount` whole goes in the installments from `first` to `total`, out of `from` and into `to`.
pub const Purchase = struct {
    from: ids.Id,
    to: ids.Id,
    amount: Money,
    total: u16,
    first: u16 = 1,
    source: ids.Source,
};
