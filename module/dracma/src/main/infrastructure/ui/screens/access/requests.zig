//! What the screens of access ask of the facade, as values: each is asked on the runner, and the gate acts on the
//! answer when it lands.
//!
//! The interface of `screens/access/requests/`, read as `screens.requests`.
const types = @import("infrastructure/ui/screens/access/requests/types.zig");
pub const Args = types.Args;
pub const Asking = types.Asking;
pub const Lists = types.Lists;
pub const Reading = types.Reading;
pub const Reply = types.Reply;
pub const Request = types.Request;
pub const Wanted = types.Wanted;
