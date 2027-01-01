//! The types of `server/ledger_routes`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");

const ids = @import("domain/shared.zig").id;
const backends = @import("infrastructure/http/server/backend.zig");
const ledger_routes = @import("infrastructure/http/server/ledger_routes/ledger_routes.zig");

/// What the two routes share: the context of their handlers.
pub const LedgerRoutes = struct {
    backend: backends.Backend,
    io: std.Io,
    /// The device the server stamps the events of the changes as.
    device: ids.Id,

    pub const register = ledger_routes.register;
};
