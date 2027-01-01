//! The types of `access/use_case`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const access = @import("application/access.zig");
const signup_code = @import("application/access.zig").signup_code;
const directories = @import("application/access/directory.zig");
const AccessDirectory = directories.AccessDirectory;
const access_use_case = @import("application/access/use_case/access_use_case.zig");

/// The keys of what the directory refuses, by what was asked.
pub const Keys = struct { not_found: []const u8, exists: []const u8 = "access.denied" };

/// A code just generated: as it is shown, for whom and how long it is good.
pub const IssuedCode = struct { code: [signup_code.len + 1]u8, login: access.Shown, lasts_ms: u64 };

/// The directory and who asks; it keeps nothing between two calls.
pub const AccessUseCase = struct {
    directory: AccessDirectory,
    /// Who asks, in the server; null where the database knows the user (standalone).
    actor: ?access.Actor = null,
    /// Criar usuário asks for the one-use code of the CPF (server).
    code_required: bool = false,

    pub const signingIn = access_use_case.signingIn;
    pub const signIn = access_use_case.signIn;
    pub const authenticate = access_use_case.authenticate;
    pub const signOut = access_use_case.signOut;
    pub const createUser = access_use_case.createUser;
    pub const issueCode = access_use_case.issueCode;
    pub const keepReloadPause = access_use_case.keepReloadPause;
    pub const ledgers = access_use_case.ledgers;
    pub const invitations = access_use_case.invitations;
    pub const createLedger = access_use_case.createLedger;
    pub const answer = access_use_case.answer;
    pub const members = access_use_case.members;
    pub const pending = access_use_case.pending;
    pub const invite = access_use_case.invite;
    pub const revoke = access_use_case.revoke;
    pub const removeMember = access_use_case.removeMember;
    pub const rename = access_use_case.rename;
    pub const importLegacy = access_use_case.importLegacy;
    pub const removeLedger = access_use_case.removeLedger;
};
