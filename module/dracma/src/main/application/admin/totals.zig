//! The recalculation of the totals by month (Administração, Manutenção): what it found, and how the screen shows the last
//! one, ready: when it ran, the ledgers checked, the sums corrected and how long it took. A sum corrected means that
//! something changed the transactions without keeping their totals, which deserves a look.
//!
//! The interface of `admin/totals/`, read as `admin.totals`.
const showing = @import("application/admin/totals/shown.zig");
pub const shown = showing.shown;
const types = @import("application/admin/totals/types.zig");
pub const Done = types.Done;
pub const Moment = types.Moment;
pub const Recount = types.Recount;
pub const Shown = types.Shown;
