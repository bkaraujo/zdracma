//! The administrator mode (`domain/admin`): who is an administrator, how long the mode lasts, and the health of the
//! `dracma` measured by the probe of the mode, as the screen Administração shows it. Whether the password typed again is
//! right is checked where the mode signs in (the server, or the database of the standalone mode); where the mode is
//! kept (the session of the server, or the facade of the standalone mode) asks here only who and for how long.
const std = @import("std");
const Allocator = std.mem.Allocator;

const HealthProbe = @import("application/ports/health_probe.zig").HealthProbe;
const admin = @import("domain/admin/admin.zig");
const health = @import("domain/admin/health.zig");

pub const AdminUseCase = struct {
    /// `dracma.admin.logins`.
    admins: []const []const u8,
    /// `dracma.admin.sudo_ms`.
    sudo_ms: u64 = admin.default_sudo_ms,
    probe: HealthProbe,

    pub fn allowed(self: AdminUseCase, login: []const u8) bool {
        return admin.allowed(self.admins, login);
    }

    /// When the mode entered at `now_ms` ends.
    pub fn until(self: AdminUseCase, now_ms: i64) i64 {
        return admin.until(now_ms, self.sudo_ms);
    }

    /// The health now, ready to show; its texts live in `scratch`.
    pub fn report(self: AdminUseCase, scratch: Allocator) !health.Report {
        return health.report(scratch, try self.probe.sample(scratch));
    }
};
