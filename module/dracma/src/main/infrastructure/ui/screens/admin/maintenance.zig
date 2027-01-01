//! Manutenção, the other tab of Administração, after the approved prototype: Recalcular totalizadores, with a dialog that
//! confirms it, and the last recalculation, in a place that is always there. It is asked apart from the health, which
//! goes on being read; what it found comes with the health read right after it.
//!
//! The interface of `screens/admin/maintenance/`, for the rest of `screens/`.
const maintenances = @import("infrastructure/ui/screens/admin/maintenance/maintenance.zig");
pub const build = maintenances.build;
pub const overlay = maintenances.overlay;
pub const settle = maintenances.settle;
pub const tabs = maintenances.tabs;
const types = @import("infrastructure/ui/screens/admin/maintenance/types.zig");
pub const Maintenance = types.Maintenance;
