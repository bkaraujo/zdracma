//! The types of `client/remote_admin_facade`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const remotes = @import("infrastructure/http/client/remote.zig");
const remote_admin_facade = @import("infrastructure/http/client/remote_admin_facade/remote_admin_facade.zig");

/// Keeps nothing of its own: the mode is in the session, on the server. `remote` is not owned.
pub const RemoteAdminFacade = struct {
    remote: *remotes.Remote,

    pub const facade = remote_admin_facade.facade;
};
