//! The administrator mode: `sudo`, who may enter it and for how long; `health`, the health of the process as the screen
//! Administração shows it; `totals`, the last recalculation of the totals by month. The use cases are `AdminUseCase` and
//! `Recounts`; the ports, `HealthProbe`, `TotalsKeeper` and, for the screen, `AdminFacade`.
//!
//! The public API of `admin`: the files of `application/admin/` are private, and the build refuses them to the rest of
//! the code (`layer`).
const facade = @import("application/admin/facade.zig");
pub const AdminFacade = facade.AdminFacade;
pub const Code = facade.Code;
pub const Sudo = facade.Sudo;
pub const health = @import("application/admin/health.zig");
const keeper = @import("application/admin/keeper.zig");
pub const TotalsKeeper = keeper.TotalsKeeper;
const probe = @import("application/admin/probe.zig");
pub const HealthProbe = probe.HealthProbe;
const recounts = @import("application/admin/recounts.zig");
pub const Clock = recounts.Clock;
pub const Recounts = recounts.Recounts;
pub const sudo = @import("application/admin/sudo.zig");
pub const totals = @import("application/admin/totals.zig");
const use_case = @import("application/admin/use_case.zig");
pub const AdminUseCase = use_case.AdminUseCase;
