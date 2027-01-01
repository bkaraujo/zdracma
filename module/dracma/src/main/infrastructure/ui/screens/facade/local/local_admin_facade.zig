//! The facade of the screen Administração in the standalone mode, with no HTTP: the mode is kept here, in memory, for
//! the user of the session; the password typed again is checked by the database (a connection opened with the user's
//! own role, and closed), and wrong ones in a row make it wait as Entrar of the server does.
//!
//! The interface of `screens/facade/local/local_admin_facade/`, for the rest of `screens/` and for `screens.zig`, which
//! gives it out.
const types = @import("infrastructure/ui/screens/facade/local/local_admin_facade/types.zig");
pub const Clock = types.Clock;
pub const LocalAdminFacade = types.LocalAdminFacade;
pub const Verifier = types.Verifier;
