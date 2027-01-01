//! Conflitos: the transactions written on another device that fell into a month already closed or into an account
//! deleted. They are out of the balances until resolved: written again (once the month is reopened) or discarded,
//! after asking.
//!
//! The interface of `screens/form/conflicts/`, for the rest of `screens/`.
const conflicts = @import("infrastructure/ui/screens/form/conflicts/conflicts.zig");
pub const reason = conflicts.reason;
const types = @import("infrastructure/ui/screens/form/conflicts/types.zig");
pub const Conflicts = types.Conflicts;
