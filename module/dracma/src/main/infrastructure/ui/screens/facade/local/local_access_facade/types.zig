//! The types of `screens/facade/local/local_access_facade`. The functions are in the other files of the directory; a
//! type names the ones that are its methods.
const access = @import("application/access.zig");
const local_access_facade = @import("infrastructure/ui/screens/facade/local/local_access_facade/local_access_facade.zig");

/// Who takes the database for this app (the claim of `standalone`); none, it is always this app's.
pub const Claim = struct {
    context: *anyopaque,
    take_fn: *const fn (*anyopaque) bool,
};

/// The use case behind the port; it must outlive the facade it gives, which points to it.
pub const LocalAccessFacade = struct {
    use_case: access.AccessUseCase,
    claimer: ?Claim = null,
    /// Who may enter the administrator mode (`dracma.admin.cpfs`).
    admins: []const []const u8 = &.{},

    pub const facade = local_access_facade.facade;
    pub const signIn = local_access_facade.signIn;
    pub const signOut = local_access_facade.signOut;
    pub const createUser = local_access_facade.createUser;
    pub const ledgers = local_access_facade.ledgers;
    pub const invitations = local_access_facade.invitations;
    pub const createLedger = local_access_facade.createLedger;
    pub const answer = local_access_facade.answer;
    pub const members = local_access_facade.members;
    pub const pending = local_access_facade.pending;
    pub const invite = local_access_facade.invite;
    pub const revoke = local_access_facade.revoke;
    pub const removeMember = local_access_facade.removeMember;
    pub const rename = local_access_facade.rename;
    pub const removeLedger = local_access_facade.removeLedger;
};
