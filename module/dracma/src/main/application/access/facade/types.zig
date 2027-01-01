//! The types of `access/facade`. The functions are in the other files of the directory; a type names the ones that are
//! its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("application/access.zig");
const access_facade = @import("application/access/facade/access_facade.zig");
const Id = @import("domain/shared.zig").id.Id;
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

/// The user signed in, or why not.
pub const SignedIn = refusals.Outcome(access.User);

/// Whether the screens of access can go on: the database is this app's alone (standalone), and the server answers
/// (client).
pub const Reach = enum {
    ready,
    /// Another `dracma` uses the database.
    in_use,
    /// The server cannot be reached.
    offline,
};

/// The facade as the mode gives it: `context` is the implementation's and goes back to it in each call.
pub const AccessFacade = struct {
    context: *anyopaque,
    /// Criar usuário asks for the one-use code of the CPF (client mode).
    code_required: bool = false,
    claim_fn: *const fn (*anyopaque) Reach,
    sign_in_fn: *const fn (*anyopaque, []const u8, []const u8) SignedIn,
    sign_out_fn: *const fn (*anyopaque) void,
    create_user_fn: *const fn (*anyopaque, access.NewUser) ?Refusal,
    ledgers_fn: *const fn (*anyopaque, Allocator) anyerror![]const access.Ledger,
    invitations_fn: *const fn (*anyopaque, Allocator) anyerror![]const access.Invitation,
    create_ledger_fn: *const fn (*anyopaque, Allocator, []const u8) ?Refusal,
    answer_fn: *const fn (*anyopaque, Id, bool) ?Refusal,
    members_fn: *const fn (*anyopaque, Allocator, Id) anyerror![]const access.Member,
    pending_fn: *const fn (*anyopaque, Allocator, Id) anyerror![]const access.Pending,
    invite_fn: *const fn (*anyopaque, Id, []const u8, ?access.Role) ?Refusal,
    revoke_fn: *const fn (*anyopaque, Id, Id) ?Refusal,
    remove_member_fn: *const fn (*anyopaque, Id, Id) ?Refusal,
    rename_fn: *const fn (*anyopaque, Id, []const u8) ?Refusal,
    remove_ledger_fn: *const fn (*anyopaque, Id, Removal) ?Refusal,
    import_legacy_fn: *const fn (*anyopaque) bool,
    /// The preferences of the user of the session.
    settings: @import("application/preferences.zig").AccountFacade,
    /// Only where a reload (F5) has a pause (client mode).
    reload_fn: ?*const fn (*anyopaque) ?Refusal = null,

    pub const claim = access_facade.claim;
    pub const signIn = access_facade.signIn;
    pub const signOut = access_facade.signOut;
    pub const createUser = access_facade.createUser;
    pub const ledgers = access_facade.ledgers;
    pub const invitations = access_facade.invitations;
    pub const createLedger = access_facade.createLedger;
    pub const answer = access_facade.answer;
    pub const members = access_facade.members;
    pub const pending = access_facade.pending;
    pub const invite = access_facade.invite;
    pub const revoke = access_facade.revoke;
    pub const removeMember = access_facade.removeMember;
    pub const rename = access_facade.rename;
    pub const removeLedger = access_facade.removeLedger;
    pub const importLegacy = access_facade.importLegacy;
    pub const reload = access_facade.reload;
};

/// The name of the ledger, and what was typed to confirm its removal.
pub const Removal = struct { name: []const u8, typed: []const u8 };
