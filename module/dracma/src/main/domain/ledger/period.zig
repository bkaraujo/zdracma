//! The legs of a period, what a leg does to a balance, and what a scope of accounts held before a day.
//!
//! The interface of `ledger/period/`, read as `ledger.period`.
const balances = @import("domain/ledger/period/balance.zig");
pub const effect = balances.effect;
pub const heldBefore = balances.heldBefore;
pub const isRealized = balances.isRealized;
pub const legEffect = balances.legEffect;
pub const legs = balances.legs;
pub const membersOf = balances.membersOf;
pub const openingOf = balances.openingOf;
pub const within = balances.within;
const types = @import("domain/ledger/period/types.zig");
pub const Balances = types.Balances;
pub const Members = types.Members;
