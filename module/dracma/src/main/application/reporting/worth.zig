//! Patrimônio as the server computes it, so that a client only draws it: what is owned and owed in a year, only the
//! realized, every value as it adds to the net worth (a debt is negative). The balance of each account of Ativo and
//! Passivo at the end of each month, with how much it changed in the year; the net worth of each month; the figures at
//! the end of the last month gone by (that of today in its year, December in a year gone by, January in one to come)
//! and what the assets are made of then; and the memória de cálculo of a value (the balance before, what raised and
//! lowered it, and the transactions). The results live in `scratch` and borrow from the ledger: valid until it changes.
//!
//! The interface of `reporting/worth/`, read as `reporting.worth`.
const types = @import("application/reporting/worth/types.zig");
pub const Asked = types.Asked;
pub const Kind = types.Kind;
pub const Line = types.Line;
pub const Memory = types.Memory;
pub const NetWorth = types.NetWorth;
pub const Part = types.Part;
pub const Row = types.Row;
pub const WorthUseCase = types.WorthUseCase;
