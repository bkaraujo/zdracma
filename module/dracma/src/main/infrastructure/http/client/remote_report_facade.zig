//! The reports of the screens in the client mode: each is asked of the routes of the screens of the ledger on the server
//! (`infrastructure/http/server/screen_routes.zig`), which computes it, so that the client only draws it. A session that
//! ended on the server is `expired`; a server that cannot be reached is refused as `server.unreachable`, anything else
//! that fails as `server.failed`. After a change made here, what it brought is taken instead (`screen_views.zig`).
//!
//! The interface of `client/remote_report_facade/`, for the rest of `client/` and for `client.zig`, which gives it out.
const types = @import("infrastructure/http/client/remote_report_facade/types.zig");
pub const RemoteReportFacade = types.RemoteReportFacade;
