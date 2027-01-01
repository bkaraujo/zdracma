//! The client mode over HTTP: `remote`, the server behind a `Transport`, and the ports of the application asked of it.
//!
//! The public API of `http/client`: the files of `infrastructure/http/client/` are private, and the build refuses them
//! to the rest of the code (`layer`).
pub const remote = @import("infrastructure/http/client/remote.zig");
const remote_access_facade = @import("infrastructure/http/client/remote_access_facade.zig");
pub const RemoteAccessFacade = remote_access_facade.RemoteAccessFacade;
const remote_admin_facade = @import("infrastructure/http/client/remote_admin_facade.zig");
pub const RemoteAdminFacade = remote_admin_facade.RemoteAdminFacade;
const remote_ledger_store = @import("infrastructure/http/client/remote_ledger_store.zig");
pub const RemoteLedgerStore = remote_ledger_store.RemoteLedgerStore;
const remote_report_facade = @import("infrastructure/http/client/remote_report_facade.zig");
pub const RemoteReportFacade = remote_report_facade.RemoteReportFacade;
const screen_views = @import("infrastructure/http/client/screen_views.zig");
pub const ScreenViews = screen_views.ScreenViews;
