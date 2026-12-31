//! Income and expense month by month.
//!
//! The interface of `reporting/evolution/`, read as `reporting.evolution`.
const monthly_of = @import("domain/reporting/evolution/monthly.zig");
pub const accountsUnder = monthly_of.accountsUnder;
pub const evolution = monthly_of.evolution;
pub const years = monthly_of.years;
const types = @import("domain/reporting/evolution/types.zig");
pub const Evolution = types.Evolution;
pub const Row = types.Row;
pub const Spec = types.Spec;
