//! The administrator mode: `sudo`, who may enter it and for how long; `health`, the health of the process as the screen
//! Administração shows it; `totals`, the last recalculation of the totals by month.
//!
//! The public API of `admin`: the files of `application/admin/` are private, and the build refuses them to the rest of the
//! code (`layer`).
pub const health = @import("application/admin/health.zig");
pub const sudo = @import("application/admin/sudo.zig");
pub const totals = @import("application/admin/totals.zig");
