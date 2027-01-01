//! The screens: `Screens`, those of the ledger; `gate`, `members` and `requests`, those of access; `admin`; `preferences`;
//! `reported`, the reports asked for; and the facades over the use cases of this process.
//!
//! The public API of `ui/screens`: the files of `infrastructure/ui/screens/` are private, and the build refuses them to
//! the rest of the code (`layer`).
pub const gate = @import("infrastructure/ui/screens/access/gate.zig");
pub const members = @import("infrastructure/ui/screens/access/members.zig");
pub const requests = @import("infrastructure/ui/screens/access/requests.zig");
pub const admin = @import("infrastructure/ui/screens/admin/admin.zig");
const local_access_facade = @import("infrastructure/ui/screens/facade/local/local_access_facade.zig");
pub const Claim = local_access_facade.Claim;
pub const LocalAccessFacade = local_access_facade.LocalAccessFacade;
const local_admin_facade = @import("infrastructure/ui/screens/facade/local/local_admin_facade.zig");
pub const Clock = local_admin_facade.Clock;
pub const LocalAdminFacade = local_admin_facade.LocalAdminFacade;
pub const Verifier = local_admin_facade.Verifier;
const local_report_facade = @import("infrastructure/ui/screens/facade/local/local_report_facade.zig");
pub const LocalReportFacade = local_report_facade.LocalReportFacade;
pub const preferences = @import("infrastructure/ui/screens/form/preferences.zig");
pub const reported = @import("infrastructure/ui/screens/form/reported.zig");
const screens = @import("infrastructure/ui/screens/screens.zig");
pub const Context = screens.Context;
pub const Screens = screens.Screens;
pub const in_use = screens.in_use;
pub const top = screens.top;
pub const unopened = screens.unopened;
