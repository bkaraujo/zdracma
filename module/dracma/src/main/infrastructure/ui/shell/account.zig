//! The preferences of the user of the session, kept with its account: read once it signs in, they take the place of the
//! ones of this device; what it changes from then on is sent. The device keeps them too (`Preferences`), for before
//! Entrar and for when they cannot be read.
//!
//! The interface of `shell/account/`, for the rest of `shell/`.
const types = @import("infrastructure/ui/shell/account/types.zig");
pub const Account = types.Account;
