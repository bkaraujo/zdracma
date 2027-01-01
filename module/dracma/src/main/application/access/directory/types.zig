//! The types of `access/directory`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("application/access.zig");
const access_directory = @import("application/access/directory/access_directory.zig");
const Id = @import("domain/shared.zig").id.Id;

/// What the directory refuses, as the storage says it.
pub const Refused = error{
    /// No such user, invitation, member or ledger, or none the user of the session can see.
    NotFound,
    /// A user with that login, or a member or an invitation of that user in that ledger, already exists.
    AlreadyExists,
    /// The role of the user of the session in that ledger does not allow it.
    Denied,
    /// The code of Criar usuário is not the one of that CPF, was used already or its time is over.
    BadCode,
};

/// What signs a user in: the CPF and the password as typed.
pub const Credentials = struct { login: []const u8, password: []const u8 };

/// `code` is the hash of the one-use code typed, where the directory asks for one.
pub const NewUser = struct { login: []const u8, name: []const u8, password: []const u8, code: []const u8 = "" };

/// A code of Criar usuário: the CPF it is for, its hash and how long it is good for.
pub const Code = struct { login: []const u8, hash: []const u8, lasts_ms: u64 };

/// An invitation to send: the CPF called into `ledger`, and the role it will have there.
pub const Invite = struct { ledger: Id, login: []const u8, role: access.Role };

/// The directory as its adapter gives it: `context` is the adapter's and goes back to it in each call.
pub const AccessDirectory = struct {
    context: *anyopaque,
    sign_in_fn: *const fn (*anyopaque, Credentials) anyerror!?access.User,
    sign_out_fn: *const fn (*anyopaque) void,
    create_user_fn: *const fn (*anyopaque, NewUser) anyerror!void,
    ledgers_fn: *const fn (*anyopaque, Allocator) anyerror![]const access.Ledger,
    invitations_fn: *const fn (*anyopaque, Allocator) anyerror![]const access.Invitation,
    create_ledger_fn: *const fn (*anyopaque, []const u8) anyerror!Id,
    answer_fn: *const fn (*anyopaque, Id, bool) anyerror!void,
    members_fn: *const fn (*anyopaque, Allocator, Id) anyerror![]const access.Member,
    pending_fn: *const fn (*anyopaque, Allocator, Id) anyerror![]const access.Pending,
    invite_fn: *const fn (*anyopaque, Invite) anyerror!void,
    revoke_fn: *const fn (*anyopaque, Id) anyerror!void,
    remove_member_fn: *const fn (*anyopaque, Id, Id) anyerror!void,
    rename_fn: *const fn (*anyopaque, Id, []const u8) anyerror!void,
    remove_ledger_fn: *const fn (*anyopaque, Id) anyerror!void,
    import_legacy_fn: *const fn (*anyopaque, []const u8) anyerror!bool,
    /// The preferences of the user of the session.
    settings: @import("application/preferences.zig").AccountStore,
    /// Only where Criar usuário asks for a code (the server).
    keep_code_fn: ?*const fn (*anyopaque, Code) anyerror!void = null,
    /// Only of the server: the pause between two reloads, in seconds.
    keep_reload_pause_fn: ?*const fn (*anyopaque, u32) anyerror!void = null,

    pub const signIn = access_directory.signIn;
    pub const signOut = access_directory.signOut;
    pub const createUser = access_directory.createUser;
    pub const keepCode = access_directory.keepCode;
    pub const keepReloadPause = access_directory.keepReloadPause;
    pub const ledgers = access_directory.ledgers;
    pub const invitations = access_directory.invitations;
    pub const createLedger = access_directory.createLedger;
    pub const answer = access_directory.answer;
    pub const members = access_directory.members;
    pub const pending = access_directory.pending;
    pub const invite = access_directory.invite;
    pub const revoke = access_directory.revoke;
    pub const removeMember = access_directory.removeMember;
    pub const rename = access_directory.rename;
    pub const removeLedger = access_directory.removeLedger;
    pub const importLegacy = access_directory.importLegacy;
};
