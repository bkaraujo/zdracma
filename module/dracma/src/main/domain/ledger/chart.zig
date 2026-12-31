//! The chart of accounts of a ledger: a tree under five roots. `edit` decides how an account is created, edited and
//! inactivated; `removal`, how one is excluded.
//!
//! The interface of `ledger/chart/`, read as `ledger.chart`.
pub const edit = @import("domain/ledger/chart/edit.zig");
pub const removal = @import("domain/ledger/chart/removal.zig");
const types = @import("domain/ledger/chart/types.zig");
pub const Account = types.Account;
pub const Chart = types.Chart;
pub const account_depth = types.account_depth;
pub const depth_max = types.depth_max;
