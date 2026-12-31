//! The money that came into and went out of the accounts of money (bank and cash), month by month, only the realized:
//! a card's purchase counts when its invoice is paid, and a move between two accounts of money counts as neither.
//!
//! The interface of `reporting/cash_flow/`, read as `reporting.cash_flow`.
const monthly_of = @import("domain/reporting/cash_flow/monthly.zig");
pub const cashFlow = monthly_of.cashFlow;
pub const isMoney = monthly_of.isMoney;
const types = @import("domain/reporting/cash_flow/types.zig");
pub const CashFlow = types.CashFlow;
pub const Spec = types.Spec;
