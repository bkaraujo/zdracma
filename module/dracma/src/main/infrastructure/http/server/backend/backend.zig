//! The functions of `server/backend`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("application/access.zig");
const Id = @import("domain/shared.zig").id.Id;
const types = @import("infrastructure/http/server/backend/types.zig");
const Backend = types.Backend;
const Postgres = types.Postgres;
const Unit = types.Unit;

/// Commits when `commit`, else rolls back; the connection goes back to the pool either way. An error means the commit
/// was not confirmed: the request must not say it was kept.
pub fn finish(self: Unit, commit: bool) !void {
    return self.finish_fn(self.context, commit);
}

/// Rolls back, for the way out of a request that failed; nothing to do once finished.
pub fn abandon(self: Unit) void {
    self.finish_fn(self.context, false) catch {};
}

/// The id of who signed in on this unit (Entrar).
pub fn signed(self: Unit) ?Id {
    return self.signed_fn(self.context);
}

/// A transaction for the request, its state in `arena`.
pub fn begin(self: Backend, arena: Allocator, actor: ?access.Actor) !Unit {
    return self.begin_fn(self.context, arena, actor);
}

/// The role of `user` in `ledger`; null when it is not in it.
pub fn roleOf(self: Backend, user: Id, ledger: Id) !?access.Role {
    return self.role_fn(self.context, user, ledger);
}

pub fn link(self: *Postgres.Open) @import("infrastructure/persistence.zig").server_access_directory.Link {
    const postgres = @import("infrastructure/http/server/backend/postgres.zig");
    return .{ .context = self, .acquire_fn = postgres.acquire, .release_fn = postgres.release };
}
