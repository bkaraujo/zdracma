//! Assets and liabilities month by month, only the realized. A liability is read as a debt.
//!
//! The interface of `reporting/net_worth/`, read as `reporting.net_worth`.
const monthly_of = @import("domain/reporting/net_worth/monthly.zig");
pub const lines = monthly_of.lines;
pub const netWorth = monthly_of.netWorth;
pub const years = monthly_of.years;
const types = @import("domain/reporting/net_worth/types.zig");
pub const Line = types.Line;
pub const LinesSpec = types.LinesSpec;
pub const Month = types.Month;
pub const NetWorth = types.NetWorth;
pub const Row = types.Row;
