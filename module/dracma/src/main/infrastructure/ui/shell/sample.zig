//! A ledger of example, for a first look at the screens: accounts like the prototype's, and the movements of the last
//! five months up to `today` (later days of this month and the next month, planned), with purchases in installments.
//!
//! The interface of `shell/sample/`, for the rest of `shell/`.
const sample = @import("infrastructure/ui/shell/sample/sample.zig");
pub const fill = sample.fill;
pub const rootOf = sample.rootOf;
const types = @import("infrastructure/ui/shell/sample/types.zig");
pub const Error = types.Error;
