//! The functions of `access/facade`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("application/access.zig");
const types = @import("application/access/facade/types.zig");
const AccessFacade = types.AccessFacade;
const Reach = types.Reach;
const Removal = types.Removal;
const SignedIn = types.SignedIn;
const Id = @import("domain/shared.zig").id.Id;
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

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
