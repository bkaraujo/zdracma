//! The facade of the screens of access in the client mode: each call goes to the routes of access of the server
//! (`infrastructure/http/server/access_routes.zig`), where the use case runs. The screens show what the server refused;
//! a server that cannot be reached is refused as `server.unreachable` (Entrar then shows its warning), anything else that
//! fails as `server.failed`. A list that cannot be read is an error. There is no data of the Java to import here.
//!
//! The interface of `client/remote_access_facade/`, for the rest of `client/` and for `client.zig`, which gives it out.
const types = @import("infrastructure/http/client/remote_access_facade/types.zig");
pub const RemoteAccessFacade = types.RemoteAccessFacade;
