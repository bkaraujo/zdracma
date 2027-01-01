//! Adapters of the port `TotalsKeeper`: the totals by month (`finance.account_month`) taken again from the legs, by the
//! same view as the writes (`finance.account_month_sum`), and only the rows that differ are changed. One transaction per
//! ledger, which holds its row, as a write does: no write of that ledger crosses it. The version stays, since no
//! transaction changed; when a sum was corrected, the row is written all the same, so that a write of the server that
//! was waiting with an older snapshot is refused as a conflict instead of clashing with the new sums.
//! Needs a live server: tested in `test/database.zig`.
//!
//! The interface of `persistence/totals_recount/`, for the rest of `persistence/` and for `persistence.zig`, which
//! gives it out.
const totals_recount = @import("infrastructure/persistence/totals_recount/totals_recount.zig");
pub const sql = totals_recount.sql;
const types = @import("infrastructure/persistence/totals_recount/types.zig");
pub const ServerTotals = types.ServerTotals;
pub const SessionTotals = types.SessionTotals;
