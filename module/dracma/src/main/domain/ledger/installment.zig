//! Purchases in installments: how many there may be, their legs and their days. `plan` sees them from a month.
//!
//! The interface of `ledger/installment/`, read as `ledger.installment`.
pub const plan = @import("domain/ledger/installment/plan.zig");
const purchases = @import("domain/ledger/installment/purchase.zig");
pub const due = purchases.due;
pub const legs = purchases.legs;
pub const onCredit = purchases.onCredit;
pub const postedOn = purchases.postedOn;
const types = @import("domain/ledger/installment/types.zig");
pub const Purchase = types.Purchase;
pub const installment_count = types.installment_count;
pub const max = types.max;
