//! The types of `screens/account_list`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const account_list = @import("infrastructure/ui/screens/account_list/account_list.zig");
const editors = @import("infrastructure/ui/widgets.zig").editor;
const lists = @import("infrastructure/ui/widgets.zig").list;

/// What a list keeps between frames; the account chosen is its caller's.
pub const List = struct {
    scroll: lists.Scroll = .{},
    /// What is typed over the list.
    filter: editors.Editor,

    pub const init = account_list.init;
    pub const deinit = account_list.deinit;
    pub const reset = account_list.reset;
};

/// What a list offers: the accounts in their order, the one chosen and how high it is (logical pixels).
pub const Offer = struct { all: []const Id, chosen: ?Id, height: i32 = 200 };
