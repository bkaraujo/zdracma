//! The functions of `access/directory`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("application/access.zig");
const types = @import("application/access/directory/types.zig");
const AccessDirectory = types.AccessDirectory;
const Code = types.Code;
const Credentials = types.Credentials;
const Invite = types.Invite;
const NewUser = types.NewUser;
const Id = @import("domain/shared.zig").id.Id;

/// Opens the session of the user; null when the login and the password do not match a user. The user is valid
/// until the session closes.
pub fn signIn(self: AccessDirectory, credentials: Credentials) !?access.User {
    return self.sign_in_fn(self.context, credentials);
}

pub fn signOut(self: AccessDirectory) void {
    self.sign_out_fn(self.context);
}

/// A user that can sign in from now on.
pub fn createUser(self: AccessDirectory, user: NewUser) !void {
    return self.create_user_fn(self.context, user);
}

/// The code of a CPF, in place of the one it had.
pub fn keepCode(self: AccessDirectory, code: Code) !void {
    const keep = self.keep_code_fn orelse return error.Denied;
    return keep(self.context, code);
}

/// The pause between two reloads (F5), in seconds, in place of the one there was.
pub fn keepReloadPause(self: AccessDirectory, seconds: u32) !void {
    const keep = self.keep_reload_pause_fn orelse return error.Denied;
    return keep(self.context, seconds);
}

/// The ledgers of the user of the session, with its role in each.
pub fn ledgers(self: AccessDirectory, scratch: Allocator) ![]const access.Ledger {
    return self.ledgers_fn(self.context, scratch);
}

/// The invitations to the user of the session that wait for an answer.
pub fn invitations(self: AccessDirectory, scratch: Allocator) ![]const access.Invitation {
    return self.invitations_fn(self.context, scratch);
}

/// A new ledger, owned by the user of the session.
pub fn createLedger(self: AccessDirectory, name: []const u8) !Id {
    return self.create_ledger_fn(self.context, name);
}

pub fn answer(self: AccessDirectory, invitation: Id, accept: bool) !void {
    return self.answer_fn(self.context, invitation, accept);
}

pub fn members(self: AccessDirectory, scratch: Allocator, ledger: Id) ![]const access.Member {
    return self.members_fn(self.context, scratch, ledger);
}

pub fn pending(self: AccessDirectory, scratch: Allocator, ledger: Id) ![]const access.Pending {
    return self.pending_fn(self.context, scratch, ledger);
}

pub fn invite(self: AccessDirectory, spec: Invite) !void {
    return self.invite_fn(self.context, spec);
}

pub fn revoke(self: AccessDirectory, invitation: Id) !void {
    return self.revoke_fn(self.context, invitation);
}

/// Takes `user` out of `ledger`; the user of the session itself leaves.
pub fn removeMember(self: AccessDirectory, ledger: Id, user: Id) !void {
    return self.remove_member_fn(self.context, ledger, user);
}

pub fn rename(self: AccessDirectory, ledger: Id, name: []const u8) !void {
    return self.rename_fn(self.context, ledger, name);
}

pub fn removeLedger(self: AccessDirectory, ledger: Id) !void {
    return self.remove_ledger_fn(self.context, ledger);
}

/// The data of the Java dracma, once, as a ledger `name` of the user of the session; false when they were imported
/// already, or there are none.
pub fn importLegacy(self: AccessDirectory, name: []const u8) !bool {
    return self.import_legacy_fn(self.context, name);
}
