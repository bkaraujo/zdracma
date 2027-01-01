//! The statement of the account of Santander ("EXTRATO DE CONTA", since November 2026): the balances in a box at the
//! top, and the movements. A description of two lines moves the first above the day and the second under it.
//!
//! The interface of `importing/layout/santander/`, for the rest of `importing/`.
const santanders = @import("infrastructure/importing/layout/santander/santander.zig");
pub const accepts = santanders.accepts;
pub const parse = santanders.parse;
