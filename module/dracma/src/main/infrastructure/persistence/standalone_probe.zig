//! The health of the standalone mode, for the screen Administração: the process, the connection of the session (the
//! user's own role), the claim on the database, and PostgreSQL measured on the connection that holds the claim (the
//! owner's, open while the mode runs). No pool, no threads of a server, no HTTP.
const std = @import("std");
const Allocator = std.mem.Allocator;

const health = @import("application/admin.zig").health;
const HealthProbe = @import("application/ports/health_probe.zig").HealthProbe;
const Process = @import("infrastructure/health/process.zig").Process;
const Directory = @import("infrastructure/persistence/postgres_access_directory.zig").PostgresAccessDirectory;
const startup = @import("infrastructure/persistence/schema/startup.zig");

/// The adapter of the port `HealthProbe`; it owns nothing of what it points to.
pub const StandaloneProbe = struct {
    process: *const Process,
    holder: *startup.Holder,
    directory: *Directory,

    pub fn probe(self: *StandaloneProbe) HealthProbe {
        return .{ .context = self, .sample_fn = sample };
    }

    // coverage: off
    fn sample(context: *anyopaque, scratch: Allocator) Allocator.Error!health.Sample {
        const self: *StandaloneProbe = @ptrCast(@alignCast(context));
        var out = try self.process.sample(scratch, .standalone);
        const login = self.directory.signedLogin();
        out.link = .{ .open = login.len > 0, .login = try scratch.dupe(u8, login), .exclusive = self.holder.holding() };
        defer self.holder.giveBack();
        const claimed = self.holder.borrow() orelse {
            out.database = .{ .unmeasured = .closed };
            return out;
        };
        const queries = @import("infrastructure/persistence/health_queries.zig");
        out.database = queries.measure(scratch, claimed).database;
        return out;
    }
};
