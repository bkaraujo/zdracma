//! A list of the accounts to choose one, indented under their groups: the group of a new account, where the
//! entries of a deleted one go, the accounts of an entry, the category of an imported line or of a project's item.
//! Over it a field filters it as it is typed: only the accounts whose name has the text stay, and Enter takes the first.
//!
//! The interface of `screens/account_list/`, for the rest of `screens/`.
const account_list = @import("infrastructure/ui/screens/account_list/account_list.zig");
pub const depthOf = account_list.depthOf;
pub const filtered = account_list.filtered;
pub const indented = account_list.indented;
pub const list = account_list.list;
pub const pick = account_list.pick;
const types = @import("infrastructure/ui/screens/account_list/types.zig");
pub const List = types.List;
pub const Offer = types.Offer;
