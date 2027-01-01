//! Parcelamentos: the purchases in installments seen from the month of the top bar. Total do mês, what is left to pay
//! after it; the totals of the months ahead in bars; and each purchase, its card, which installment counts in the month
//! (with a bar of how far it went), its value and what is left. A click on the row opens the drawer of the entry.
//! It only draws the report of Parcelamentos (`reported.zig`): in the client mode the server computes it.
//!
//! The interface of `screens/form/installments/`, for the rest of `screens/`.
const types = @import("infrastructure/ui/screens/form/installments/types.zig");
pub const Installments = types.Installments;
