//! The types of `server/guard`. The functions are in `guard.zig`; a type names the ones that are its methods.
const access = @import("application/access.zig");
const ids = @import("domain/shared.zig").id;
const Backend = @import("infrastructure/http/server/backend.zig").Backend;
const guard = @import("infrastructure/http/server/guard/guard.zig");
const sessions = @import("infrastructure/http/server/sessions.zig");

/// What the guard found, for the route.
pub const Ticket = struct {
    actor: access.Actor,
    session: sessions.Session,
    /// The token of the request, for Sair.
    token: []const u8,
};

/// The context of the filter: it borrows the sessions and the backend of the server, and must outlive the filter.
pub const Guard = struct {
    sessions: *sessions.Sessions,
    backend: Backend,
    /// Whether the database is still of the server; none, it always is.
    claim: ?Claim = null,

    /// The claim of the server on the database, asked at each request that writes: false from `held_fn` refuses it.
    pub const Claim = struct {
        context: *const anyopaque,
        held_fn: *const fn (*const anyopaque) bool,
    };

    pub const filter = guard.filter;
    pub const run = guard.run;
    pub const pass = guard.pass;
};

/// A path under a ledger: its id, and `tail`, what follows it, from the slash on (empty for the ledger itself).
pub const LedgerRoute = struct { ledger: ids.Id, tail: []const u8 };
