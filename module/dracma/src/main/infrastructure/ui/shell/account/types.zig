//! The types of `shell/account`. The functions are in `account.zig`; a type names the ones that are its methods.
const AccountFacade = @import("application/preferences.zig").AccountFacade;
const domain = @import("domain/preferences.zig");
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const account = @import("infrastructure/ui/shell/account/account.zig");
const Ask = @import("infrastructure/ui/shell/runner.zig").Ask;

pub const Nothing = struct {};

pub const Kept = struct { refused: ?Refusal };

/// What is asked of the account of the session, one reading and one change at a time.
pub const Account = struct {
    loading: Ask(AccountFacade, Nothing, anyerror![]const domain.Named, account.load),
    keeping: Ask(AccountFacade, []const domain.Named, Kept, account.keep),
    /// The preferences of this session were asked for.
    asked: bool = false,

    pub const init = account.init;
    pub const deinit = account.deinit;
    pub const follow = account.follow;
};
