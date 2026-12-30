//! Driving port of the screens of access (Entrar, Criar usuário, Escolher livro, Livro e membros): everything they ask,
//! in one place. A write answers what was refused, or null; a storage that fails is refused as `storage.unavailable`.
//! A list that cannot be read is an error, which the screen says.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("domain/access/access.zig");
const Id = @import("domain/shared/id.zig").Id;
const refusals = @import("domain/shared/refusal.zig");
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
    settings: @import("application/ports/account_settings.zig").AccountFacade,
    /// Only where a reload (F5) has a pause (client mode).
    reload_fn: ?*const fn (*anyopaque) ?Refusal = null,

    /// Takes the database for this app, or reaches the server: what stops the screens, if anything.
    pub fn claim(self: AccessFacade) Reach {
        return self.claim_fn(self.context);
    }

    /// The user is valid until the session closes.
    pub fn signIn(self: AccessFacade, login: []const u8, password: []const u8) SignedIn {
        return self.sign_in_fn(self.context, login, password);
    }

    pub fn signOut(self: AccessFacade) void {
        self.sign_out_fn(self.context);
    }

    pub fn createUser(self: AccessFacade, user: access.NewUser) ?Refusal {
        return self.create_user_fn(self.context, user);
    }

    pub fn ledgers(self: AccessFacade, scratch: Allocator) ![]const access.Ledger {
        return self.ledgers_fn(self.context, scratch);
    }

    pub fn invitations(self: AccessFacade, scratch: Allocator) ![]const access.Invitation {
        return self.invitations_fn(self.context, scratch);
    }

    /// `scratch` holds the other ledgers of the user, whose names the new one cannot take.
    pub fn createLedger(self: AccessFacade, scratch: Allocator, name: []const u8) ?Refusal {
        return self.create_ledger_fn(self.context, scratch, name);
    }

    pub fn answer(self: AccessFacade, invitation: Id, accept: bool) ?Refusal {
        return self.answer_fn(self.context, invitation, accept);
    }

    pub fn members(self: AccessFacade, scratch: Allocator, ledger: Id) ![]const access.Member {
        return self.members_fn(self.context, scratch, ledger);
    }

    pub fn pending(self: AccessFacade, scratch: Allocator, ledger: Id) ![]const access.Pending {
        return self.pending_fn(self.context, scratch, ledger);
    }

    pub fn invite(self: AccessFacade, ledger: Id, login: []const u8, role: ?access.Role) ?Refusal {
        return self.invite_fn(self.context, ledger, login, role);
    }

    /// Cancels `invitation`, of `ledger`.
    pub fn revoke(self: AccessFacade, ledger: Id, invitation: Id) ?Refusal {
        return self.revoke_fn(self.context, ledger, invitation);
    }

    pub fn removeMember(self: AccessFacade, ledger: Id, user: Id) ?Refusal {
        return self.remove_member_fn(self.context, ledger, user);
    }

    pub fn rename(self: AccessFacade, ledger: Id, name: []const u8) ?Refusal {
        return self.rename_fn(self.context, ledger, name);
    }

    pub fn removeLedger(self: AccessFacade, ledger: Id, removal: Removal) ?Refusal {
        return self.remove_ledger_fn(self.context, ledger, removal);
    }

    /// The data of the Java dracma as a ledger of the user of the session, on the first sign in to the database: true
    /// when they came now. One that fails is logged, and they come on the next sign in.
    pub fn importLegacy(self: AccessFacade) bool {
        return self.import_legacy_fn(self.context);
    }

    /// Whether what the window shows may be read again now (F5): null, or how long to wait.
    pub fn reload(self: AccessFacade) ?Refusal {
        const ask = self.reload_fn orelse return null;
        return ask(self.context);
    }
};

/// The name of the ledger, and what was typed to confirm its removal.
pub const Removal = struct { name: []const u8, typed: []const u8 };
