//! The types of `server/access_routes`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const access_routes = @import("infrastructure/http/server/access_routes/access_routes.zig");
const backends = @import("infrastructure/http/server/backend.zig");
const sessions = @import("infrastructure/http/server/sessions.zig");

/// What the routes of access work with. Each handler gets it back as its context.
pub const AccessRoutes = struct {
    sessions: *sessions.Sessions,
    backend: backends.Backend,
    /// Whether Criar usuário is open (`dracma.server.session.signup`).
    signup: bool = true,
    /// Who may enter the administrator mode (`dracma.admin.cpfs`): Entrar tells the client.
    admins: []const []const u8 = &.{},

    pub const register = access_routes.register;
};
