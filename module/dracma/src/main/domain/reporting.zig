//! The reports of a ledger, from the sums by account and month: `sums`, `evolution`, `net_worth` and `cash_flow`.
//!
//! The public API of `reporting`: the files of `reporting/` are private, and the build refuses them to the rest of the
//! code (`layer`).
pub const cash_flow = @import("domain/reporting/cash_flow.zig");
pub const evolution = @import("domain/reporting/evolution.zig");
pub const net_worth = @import("domain/reporting/net_worth.zig");
pub const sums = @import("domain/reporting/sums.zig");
