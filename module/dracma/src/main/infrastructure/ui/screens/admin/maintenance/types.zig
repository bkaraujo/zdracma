//! The types of `screens/admin/maintenance`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const maintenances = @import("infrastructure/ui/screens/admin/maintenance/maintenance.zig");
const requests = @import("infrastructure/ui/screens/admin/requests.zig");

/// What the tab keeps between frames, and the recalculation on its way.
pub const Maintenance = struct {
    /// The tab shown; the screen opens on Saúde.
    tab: usize = 0,
    asking: requests.Asking,
    /// The dialog is open.
    confirming: bool = false,
    /// A recalculation ended: the health, which brings it, is read as soon as it can be.
    stale: bool = false,

    pub const init = maintenances.init;
    pub const deinit = maintenances.deinit;
    pub const clear = maintenances.clear;
};
