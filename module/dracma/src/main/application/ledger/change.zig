//! Use case of the changes the screens ask of a ledger: each one is decided by the rules of the domain and written as
//! events only when accepted, through the port `LedgerBook`. What comes back is the refusal the screen shows as it is,
//! or null when it was written: the screen decides nothing. A change the storage did not keep comes back the same way.
//!
//! The interface of `ledger/change/`, for the rest of `ledger` and for `ledger.zig`, which gives it out.
const types = @import("application/ledger/change/types.zig");
pub const ChangeUseCase = types.ChangeUseCase;
