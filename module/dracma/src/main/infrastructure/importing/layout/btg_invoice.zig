//! The invoice of the card of BTG Pactual: the entries in two columns, each its day (`10 Dez`), description and value.
//! A purchase abroad is written in dollars and followed by its conversion to reais; the payment of the last invoice is of
//! the checking account and not of this one.
//!
//! The interface of `importing/layout/btg_invoice/`, for the rest of `importing/`.
const btg_invoice = @import("infrastructure/importing/layout/btg_invoice/btg_invoice.zig");
pub const accepts = btg_invoice.accepts;
pub const parse = btg_invoice.parse;
