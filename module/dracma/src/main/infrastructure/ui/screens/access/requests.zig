//! What the screens of access ask of the facade, as values: each is asked on the runner, and the gate acts on the
//! answer when it lands.
const Allocator = @import("std").mem.Allocator;

const facades = @import("application/ports/access_facade.zig");
const Facade = facades.AccessFacade;
const access = @import("domain/access/access.zig");
const Id = @import("domain/shared/id.zig").Id;
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const Ask = @import("infrastructure/ui/shell/runner.zig").Ask;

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
    reach: facades.Reach,
    signed: facades.SignedIn,
    /// A write: what was refused, or null.
    written: ?Refusal,
    imported: bool,
    done,
};

/// The request wiped of its passwords once it is over.
pub const Args = struct { request: Request };

fn perform(facade: Facade, scratch: Allocator, args: Args) Reply {
    return switch (args.request) {
        .reach => .{ .reach = facade.claim() },
        .sign_in => |found| .{ .signed = facade.signIn(found.login, found.password) },
        .create_user => |found| .{ .written = facade.createUser(.{
            .login = found.login,
            .name = found.name,
            .password = found.password,
            .repeat = found.repeat,
            .code = found.code,
        }) },
        .import_legacy => .{ .imported = facade.importLegacy() },
        .sign_out => blk: {
            facade.signOut();
            break :blk .done;
        },
        .answer => |found| .{ .written = facade.answer(found.invitation, found.accept) },
        .create_ledger => |found| .{ .written = facade.createLedger(scratch, found.name) },
        .rename => |found| .{ .written = facade.rename(found.ledger, found.name) },
        .invite => |found| .{ .written = facade.invite(found.ledger, found.login, found.role) },
        .revoke => |found| .{ .written = facade.revoke(found.ledger, found.invitation) },
        .remove_member => |found| .{ .written = facade.removeMember(found.ledger, found.user) },
        .leave_ledger => |found| .{ .written = facade.removeMember(found.ledger, found.user) },
        .remove_ledger => |found| .{ .written = facade.removeLedger(found.ledger, .{ .name = found.name, .typed = found.typed }) },
        .reload => .{ .written = facade.reload() },
    };
}

/// One `Request` at a time on the runner, and its answer until it is taken.
pub const Asking = Ask(Facade, Args, Reply, perform);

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

fn list(facade: Facade, scratch: Allocator, wanted: Wanted) anyerror!Lists {
    var found: Lists = .{};
    if (wanted.ledger) |ledger| {
        found.members = try facade.members(scratch, ledger.id);
        if (ledger.owner) found.pending = try facade.pending(scratch, ledger.id);
        return found;
    }
    found.ledgers = try facade.ledgers(scratch);
    found.invitations = try facade.invitations(scratch);
    return found;
}

/// The lists being read, apart from what is asked by `Asking`.
pub const Reading = Ask(Facade, Wanted, anyerror!Lists, list);
