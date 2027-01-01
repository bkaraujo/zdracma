//! The types of `ledger/budgets`. Their methods are in `writing.zig`.
const std = @import("std");

const writing_of = @import("domain/ledger/budgets/writing.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const Money = money.Money;

/// What is planned for an account in a month (1 to 12); `budget.save` takes only positive amounts.
pub const Item = struct { account: Id, month: u8, amount: Money };

/// A year whole: writing it replaces what the year had.
pub const Budget = struct { year: u16, items: []const Item };

/// The budgets of a ledger, by year.
pub const Budgets = struct {
    /// Owns the items; what is replaced lives until `deinit`.
    arena: std.heap.ArenaAllocator,
    years: std.array_hash_map.Auto(u16, []const Item) = .empty,

    pub const init = writing_of.init;
    pub const deinit = writing_of.deinit;
    pub const get = writing_of.get;
    pub const put = writing_of.put;
    pub const list = writing_of.list;
    pub const rebase = writing_of.rebase;
    pub const rebaseYear = writing_of.rebaseYear;
};
