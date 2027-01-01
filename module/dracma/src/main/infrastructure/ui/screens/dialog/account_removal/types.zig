//! The types of `screens/dialog/account_removal`. The functions are in the other files of the directory; a type names
//! the ones that are its methods.
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const pickers = @import("infrastructure/ui/screens/account_list.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const account_removal = @import("infrastructure/ui/screens/dialog/account_removal/account_removal.zig");
const waits = @import("infrastructure/ui/screens/wait.zig");

/// The dialog between frames: open while `account`, the one to delete, is not null.
pub const Removal = struct {
    account: ?Id = null,
    /// Where its entries go.
    rebase: ?Id = null,
    list: pickers.List,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

    pub const init = account_removal.init;
    pub const deinit = account_removal.deinit;
    pub const ask = account_removal.ask;
    pub const build = account_removal.build;
};
