//! The types of `projects/link`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const model = @import("domain/ledger.zig").transaction;
const Leg = model.Leg;
const Transaction = model.Transaction;
const stores = @import("domain/ledger.zig").projects;
const Item = stores.Item;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;

/// Where a row goes: `on` an item that exists (without one it is refused), or on a new one.
pub const Link = union(enum) {
    on: struct { project: Id, item: ?Id },
    /// A new item, made from the legs of the same project and memo; `id` is that of the item.
    fresh: struct { project: Id, id: Id },
};

/// The legs of the purchase with this account and memo, in every installment, and where they go.
pub const Row = struct { account: Id, memo: ?[]const u8 = null, link: Link };

/// The transaction with its legs on the items, and the items made on the way.
pub const Linked = struct { transaction: Transaction, items: []const Item };

/// A transaction being linked: `legs` is a copy, whose items `place` fills in.
pub const Draft = struct {
    ledger: *const Ledger,
    a: Allocator,
    transaction: Transaction,
    rows: []const Row,
    legs: []Leg,
    items: std.ArrayList(Item) = .empty,
    /// The memo of the rows of each item made.
    memos: std.ArrayList(?[]const u8) = .empty,
};

/// What a new item spends in all, and the account that spends the most; null when none is of expense.
pub const Spent = struct { total: money.Money = .zero, account: ?Id = null };
