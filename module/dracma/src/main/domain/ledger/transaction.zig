//! The transactions of a ledger, each with its legs. `creation`, `update` and `reversal` decide what may be written; `check`
//! has the rules of texts and legs; `lines` shows an entry as pairs of legs; `queries` lists them.
//!
//! The interface of `ledger/transaction/`, read as `ledger.transaction`.
pub const check = @import("domain/ledger/transaction/check.zig");
pub const creation = @import("domain/ledger/transaction/creation.zig");
pub const lines = @import("domain/ledger/transaction/lines.zig");
pub const marks = @import("domain/ledger/transaction/marks.zig");
pub const queries = @import("domain/ledger/transaction/queries.zig");
pub const reversal = @import("domain/ledger/transaction/reversal.zig");
const types = @import("domain/ledger/transaction/types.zig");
pub const Direction = types.Direction;
pub const Leg = types.Leg;
pub const LegKind = types.LegKind;
pub const Status = types.Status;
pub const Transaction = types.Transaction;
pub const Transactions = types.Transactions;
pub const update = @import("domain/ledger/transaction/update.zig");
