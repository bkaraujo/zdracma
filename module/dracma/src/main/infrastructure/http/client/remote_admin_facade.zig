//! The facade of the screen Administração in the client mode: each call goes to the routes of the administrator mode
//! of the server (`infrastructure/http/server/admin_routes.zig`), where the mode is kept in the session and the health
//! is measured. The screen shows what the server refused; a server that cannot be reached is refused as
//! `server.unreachable`, anything else that fails as `server.failed`.
//!
//! The interface of `client/remote_admin_facade/`, for the rest of `client/` and for `client.zig`, which gives it out.
const types = @import("infrastructure/http/client/remote_admin_facade/types.zig");
pub const RemoteAdminFacade = types.RemoteAdminFacade;
