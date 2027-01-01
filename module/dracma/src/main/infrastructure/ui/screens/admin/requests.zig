//! What Administração asks of its facade, as values: each is asked on the runner, and the screen acts on the answer
//! when it lands.
//!
//! The interface of `screens/admin/requests/`, for the rest of `screens/`.
const types = @import("infrastructure/ui/screens/admin/requests/types.zig");
pub const Args = types.Args;
pub const Asking = types.Asking;
pub const Lanes = types.Lanes;
pub const Reply = types.Reply;
pub const Request = types.Request;
