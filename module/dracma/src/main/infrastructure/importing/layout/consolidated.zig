//! The monthly statement of Santander ("EXTRATO CONSOLIDADO INTELIGENTE", until October 2026). Only the movement of the
//! checking account is read, from under its header: a day opens the movements of that day; a movement starts a little left
//! of its column, what tells more of it stands in the column; the first "SALDO EM" is the initial balance, the next the
//! final, and ends it.
//!
//! The interface of `importing/layout/consolidated/`, for the rest of `importing/`.
const consolidated = @import("infrastructure/importing/layout/consolidated/consolidated.zig");
pub const accepts = consolidated.accepts;
pub const parse = consolidated.parse;
