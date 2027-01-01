//! The statement of the account of BTG Pactual: a line per movement; after those of a day, its balance ("Saldo
//! Diário"), which takes the yield of the account that no line shows. A cell of two lines moves its first line above the
//! movement, which takes it.
//!
//! The interface of `importing/layout/btg/`, for the rest of `importing/`.
const btgs = @import("infrastructure/importing/layout/btg/btg.zig");
pub const accepts = btgs.accepts;
pub const parse = btgs.parse;
pub const yield_name = btgs.yield_name;
