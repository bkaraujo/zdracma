//! Driven port: where the users, the ledgers, their members and the invitations are kept, and who the user of the
//! session is. The adapter (a database, memory) is given by whoever builds the application; the database decides who
//! may do what. What it refuses comes back as one of `Refused`; any other error is of the storage.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("domain/access/access.zig");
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
    settings: @import("application/ports/account_settings.zig").AccountStore,
    /// Only where Criar usuário asks for a code (the server).
    keep_code_fn: ?*const fn (*anyopaque, Code) anyerror!void = null,
    /// Only of the server: the pause between two reloads, in seconds.
    keep_reload_pause_fn: ?*const fn (*anyopaque, u32) anyerror!void = null,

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
};
