//! The types of `budget`. The functions are in `rules.zig`; a type names the ones that are its methods.
const std = @import("std");

const rules_of = @import("domain/budget/rules.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const Money = money.Money;

/// What is planned for an account in a month (1 to 12); `save` takes only positive amounts.
pub const Item = struct { account: Id, month: u8, amount: Money };

/// A year whole: writing it replaces what the year had.
pub const Budget = struct { year: u16, items: []const Item };

/// The budgets of a ledger, by year.
pub const Budgets = struct {
    /// Owns the items; what is replaced lives until `deinit`.
    arena: std.heap.ArenaAllocator,
    years: std.array_hash_map.Auto(u16, []const Item) = .empty,

    pub const init = rules_of.init;
    pub const deinit = rules_of.deinit;
    pub const get = rules_of.get;
    pub const put = rules_of.put;
    pub const list = rules_of.list;
    pub const rebase = rules_of.rebase;
    pub const rebaseYear = rules_of.rebaseYear;
};
