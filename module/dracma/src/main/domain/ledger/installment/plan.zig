//! The purchases in installments seen from a month: the installment that counts in it and what is left after it.
//!
//! The interface of `ledger/installment/plan/`, read as `ledger.installment.plan`.
const months = @import("domain/ledger/installment/plan/month.zig");
pub const of = months.of;
pub const totalOf = months.totalOf;
const types = @import("domain/ledger/installment/plan/types.zig");
pub const Month = types.Month;
pub const Plan = types.Plan;
