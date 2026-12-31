//! The administrator mode (`application/admin.zig`): who is an administrator, how long the mode lasts, and the health of the
//! `dracma` measured by the probe of the mode, as the screen Administração shows it. Whether the password typed again is
//! right is checked where the mode signs in (the server, or the database of the standalone mode); where the mode is
//! kept (the session of the server, or the facade of the standalone mode) asks here only who and for how long.
const std = @import("std");
const Allocator = std.mem.Allocator;

const admin = @import("application/admin.zig").sudo;
const health = @import("application/admin.zig").health;
const HealthProbe = @import("application/ports/health_probe.zig").HealthProbe;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.application.usecases";

/// The settings of the mode and what measures the health; whether the mode is on is kept elsewhere.
pub const AdminUseCase = struct {
    /// `dracma.admin.cpfs`.
    admins: []const []const u8,
    /// `dracma.admin.sudo_ms`.
    sudo_ms: u64 = admin.default_sudo_ms,
    probe: HealthProbe,
    recounts: *@import("application/usecases/recounts.zig").Recounts,

    pub fn allowed(self: AdminUseCase, login: []const u8) bool {
        return admin.allowed(self.admins, login);
    }

    /// When the mode entered at `now_ms` ends.
    pub fn until(self: AdminUseCase, now_ms: i64) i64 {
        return admin.until(now_ms, self.sudo_ms);
    }

    /// Says in the log how asking for the mode ended, for whoever keeps it: entered, or the password refused.
    pub fn answered(self: AdminUseCase, entered: bool) void {
        const logger = @import("commons/logger.zig");
        if (entered) {
            logger.info(module_name, "administrator mode entered for {d} ms", .{self.sudo_ms});
        } else logger.info(module_name, "administrator mode refused", .{});
    }

    /// The health now, ready to show; its texts live in `scratch`.
    pub fn report(self: AdminUseCase, scratch: Allocator) !health.Report {
        var out = try health.report(scratch, try self.probe.sample(scratch));
        out.totals = try self.recounts.shown(scratch);
        return out;
    }
};
