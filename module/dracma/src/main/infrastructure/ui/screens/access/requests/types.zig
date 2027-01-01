//! The types of `screens/access/requests`.
const access = @import("application/access.zig");
const Facade = access.AccessFacade;
const Id = @import("domain/shared.zig").id.Id;
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const requests = @import("infrastructure/ui/screens/access/requests/requests.zig");
const Ask = @import("infrastructure/ui/shell.zig").runner.Ask;

/// One call to the facade and what it takes; some fields are only for what is told when the answer lands.
pub const Request = union(enum) {
    /// Whether the screens can go on, with what to tell when they can.
    reach: struct { notice: []const u8 },
    sign_in: struct { login: []const u8, password: []const u8 },
    create_user: struct { login: []const u8, name: []const u8, password: []const u8, repeat: []const u8, code: []const u8 },
    import_legacy,
    sign_out,
    answer: struct { invitation: Id, ledger: []const u8, accept: bool },
    create_ledger: struct { name: []const u8 },
    rename: struct { ledger: Id, name: []const u8 },
    invite: struct { ledger: Id, login: []const u8, role: ?access.Role },
    revoke: struct { ledger: Id, invitation: Id, login: []const u8 },
    remove_member: struct { ledger: Id, user: Id },
    leave_ledger: struct { ledger: Id, user: Id },
    remove_ledger: struct { ledger: Id, name: []const u8, typed: []const u8 },
    /// Whether F5 may read again now.
    reload,
};

/// The answer to a `Request`, by its shape: several requests share one.
pub const Reply = union(enum) {
    reach: access.Reach,
    signed: access.SignedIn,
    /// A write: what was refused, or null.
    written: ?Refusal,
    imported: bool,
    done,
};

/// The request wiped of its passwords once it is over.
pub const Args = struct { request: Request };

/// One `Request` at a time on the runner, and its answer until it is taken.
pub const Asking = Ask(Facade, Args, Reply, requests.perform);

/// The lists of a screen: of the ledger open (its members and, for its owner, the invitations sent), or of Escolher
/// livro.
pub const Wanted = struct { ledger: ?struct { id: Id, owner: bool } };

/// What `Wanted` brings: only the lists of the screen asked for are filled, in the arena of the answer.
pub const Lists = struct {
    ledgers: []const access.Ledger = &.{},
    invitations: []const access.Invitation = &.{},
    members: []const access.Member = &.{},
    pending: []const access.Pending = &.{},
};

/// The lists being read, apart from what is asked by `Asking`.
pub const Reading = Ask(Facade, Wanted, anyerror!Lists, requests.list);
