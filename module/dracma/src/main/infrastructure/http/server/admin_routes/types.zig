//! The types of `server/admin_routes`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const AdminUseCase = @import("application/admin.zig").AdminUseCase;
const admin_routes = @import("infrastructure/http/server/admin_routes/admin_routes.zig");
const backends = @import("infrastructure/http/server/backend.zig");
const sessions = @import("infrastructure/http/server/sessions.zig");

/// What the routes of the administrator mode work with. Each handler gets it back as its context.
pub const AdminRoutes = struct {
    sessions: *sessions.Sessions,
    backend: backends.Backend,
    use_case: AdminUseCase,
    /// Tells when the mode ends, in local time; none, the client is not told.
    process: ?*const @import("infrastructure/health.zig").process.Process = null,

    pub const register = admin_routes.register;
};
