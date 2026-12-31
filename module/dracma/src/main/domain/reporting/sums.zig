//! What goes into and out of each account by month, by effective day, and the lines behind a value of a report.
//!
//! The interface of `reporting/sums/`, read as `reporting.sums`.
const flows_of = @import("domain/reporting/sums/flows.zig");
pub const entries = flows_of.entries;
pub const flows = flows_of.flows;
pub const years = flows_of.years;
const types = @import("domain/reporting/sums/types.zig");
pub const EntriesSpec = types.EntriesSpec;
pub const Entry = types.Entry;
pub const Flow = types.Flow;
pub const Flows = types.Flows;
pub const Key = types.Key;
