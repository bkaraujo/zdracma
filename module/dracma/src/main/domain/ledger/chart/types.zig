//! The types of `ledger/chart` and the limit of its levels. The functions are in the other files of the directory; a type
//! names the ones that are its methods.
const std = @import("std");

const tree = @import("domain/ledger/chart/tree.zig");
const writing = @import("domain/ledger/chart/writing.zig");
const Type = @import("domain/ledger/kind.zig").Type;
const Id = @import("domain/shared.zig").id.Id;
const Limit = @import("domain/shared.zig").limit.Limit;

/// An account of the chart; only the roots have no parent.
pub const Account = struct {
    id: Id,
    /// Given once by `Chart.put`, which numbers a new one that comes with 0.
    sequence: u32 = 0,
    parent: ?Id,
    name: []const u8,
    type: Type,
    inactive: bool = false,
    /// Days of closing and of payment of a card.
    closing_day: ?u8 = null,
    due_day: ?u8 = null,
};

/// The most levels an account may be under its root: what `chart.edit` lets be made. What was written before the limit
/// is read as it is.
pub const account_depth = Limit.of(.{ .id = "account.depth", .max = 2 });
pub const depth_max = account_depth.max;

/// The accounts of a ledger, a tree by their `parent`.
pub const Chart = struct {
    /// Owns the names; a replaced one stays until `deinit`.
    arena: std.heap.ArenaAllocator,
    /// In the order of writing.
    accounts: std.array_hash_map.Auto(Id, Account) = .empty,

    pub const init = writing.init;
    pub const deinit = writing.deinit;
    pub const put = writing.put;
    pub const remove = writing.remove;

    pub const find = tree.find;
    pub const get = tree.get;
    pub const parentOf = tree.parentOf;
    pub const accounting = tree.accounting;
    pub const rootOf = tree.rootOf;
    pub const depth = tree.depth;
    pub const pickable = tree.pickable;
    pub const group = tree.group;
    pub const within = tree.within;
    pub const frozen = tree.frozen;
    pub const hasChildren = tree.hasChildren;
    pub const children = tree.children;
    pub const ordered = tree.ordered;
    pub const subtree = tree.subtree;
    pub const rootIds = tree.rootIds;
    pub const expenses = tree.expenses;
};
