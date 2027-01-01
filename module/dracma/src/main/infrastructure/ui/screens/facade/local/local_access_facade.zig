//! The facade of the screens of access that answers by calling the use case, with no HTTP. What the storage fails is
//! refused as `storage.unavailable`, or `storage.unclaimed` when the database is no longer this app's (and logged), so the screens say it and go on.
//!
//! The interface of `screens/facade/local/local_access_facade/`, for the rest of `screens/` and for `screens.zig`,
//! which gives it out.
const types = @import("infrastructure/ui/screens/facade/local/local_access_facade/types.zig");
pub const Claim = types.Claim;
pub const LocalAccessFacade = types.LocalAccessFacade;
