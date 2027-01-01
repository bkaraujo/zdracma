//! The invoice of the card of Santander: the detail in two columns, each entry its day (`dd/mm`), description,
//! installment and value in reais. A purchase leaves the card; a credit comes back; the payment of the last invoice is of
//! the checking account and not of this one.
//!
//! The interface of `importing/layout/santander_invoice/`, for the rest of `importing/`.
const santander_invoice = @import("infrastructure/importing/layout/santander_invoice/santander_invoice.zig");
pub const accepts = santander_invoice.accepts;
pub const parse = santander_invoice.parse;
