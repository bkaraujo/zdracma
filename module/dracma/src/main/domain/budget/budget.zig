//! One budget by year: what each account of income or expense is expected to move by month.
const std = @import("std");
const Allocator = std.mem.Allocator;

const charts = @import("domain/ledger/chart.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const Limit = @import("domain/shared/limit.zig").Limit;
const money = @import("domain/shared/money.zig");
const Money = money.Money;
const refusals = @import("domain/shared/refusal.zig");
const Refusal = refusals.Refusal;

/// The years a budget may be of.
pub const budget_year = Limit.of(.{ .id = "budget.year", .min = 1900, .max = 9999 });
pub const year_min = budget_year.min;
pub const year_max = budget_year.max;

/// What is planned for an account in a month (1 to 12); `save` takes only positive amounts.
pub const Item = struct { account: Id, month: u8, amount: Money };
/// A year whole: writing it replaces what the year had.
pub const Budget = struct { year: u16, items: []const Item };

/// The budgets of a ledger, by year.
pub const Budgets = struct {
    /// Owns the items; what is replaced lives until `deinit`.
    arena: std.heap.ArenaAllocator,
    years: std.array_hash_map.Auto(u16, []const Item) = .empty,

    pub fn init(gpa: Allocator) Budgets {
        return .{ .arena = .init(gpa) };
    }

    pub fn deinit(self: *Budgets) void {
        self.arena.deinit();
    }

    /// Empty when there is none.
    pub fn get(self: *const Budgets, year: u16) Budget {
        return .{ .year = year, .items = self.years.get(year) orelse &.{} };
    }

    /// Replaces the whole year.
    pub fn put(self: *Budgets, budget: Budget) Allocator.Error!void {
        const arena = self.arena.allocator();
        try self.years.put(arena, budget.year, try arena.dupe(Item, budget.items));
    }

    /// The years there are, in order.
    pub fn list(self: *const Budgets, scratch: Allocator) Allocator.Error![]const u16 {
        const result = try scratch.dupe(u16, self.years.keys());
        std.mem.sort(u16, result, {}, std.sort.asc(u16));
        return result;
    }

    /// Takes what is planned for `accounts` out, adding it to `into` when there is one, by year and month.
    pub fn rebase(self: *Budgets, scratch: Allocator, accounts: []const Id, into: ?Id) Allocator.Error!void {
        for (self.years.keys()) |year| try self.rebaseYear(scratch, year, accounts, into);
    }

    fn rebaseYear(self: *Budgets, scratch: Allocator, year: u16, accounts: []const Id, into: ?Id) Allocator.Error!void {
        var kept: std.ArrayList(Item) = .empty;
        var moved: std.ArrayList(Item) = .empty;
        for (self.get(year).items) |item| {
            const list_of = if (contains(accounts, item.account)) &moved else &kept;
            try list_of.append(scratch, item);
        }
        if (moved.items.len == 0) return;
        if (into) |target| try add(scratch, &kept, moved.items, target);
        try self.put(.{ .year = year, .items = kept.items });
    }
};

fn contains(accounts: []const Id, account: Id) bool {
    for (accounts) |each| {
        if (ids.eql(each, account)) return true;
    }
    return false;
}

/// Sums `moved` into the items of `into`, up to the greatest amount.
fn add(scratch: Allocator, items: *std.ArrayList(Item), moved: []const Item, into: Id) Allocator.Error!void {
    for (moved) |item| {
        if (find(items.items, into, item.month)) |found| {
            const total = found.amount.plus(item.amount);
            found.amount = if (total.order(money.max_leg) == .gt) money.max_leg else total;
        } else {
            try items.append(scratch, .{ .account = into, .month = item.month, .amount = item.amount });
        }
    }
}

fn find(items: []Item, account: Id, month: u8) ?*Item {
    for (items) |*item| {
        if (item.month == month and ids.eql(item.account, account)) return item;
    }
    return null;
}

/// Whether the account may be planned: it is of income or expense.
pub fn plans(chart: *const charts.Chart, account: Id) bool {
    const found = chart.find(account) orelse return false;

    const kind = @import("domain/ledger/kind.zig");
    return kind.flags(chart.rootOf(found).type).evolution;
}

/// Only decides; `Budgets.put` writes. `stored` is what the year has: what it plans for an account that got subaccounts
/// later may stay as it is, else no other value of the year could be saved.
pub fn save(chart: *const charts.Chart, stored: []const Item, budget: Budget) refusals.Outcome(Budget) {
    if (!budget_year.holds(budget.year)) return .{ .refused = outOfRange() };
    for (budget.items, 0..) |item, i| {
        if (refusalOf(budget.items[0..i], item)) |refused| return .{ .refused = refused };
        if (!plans(chart, item.account) or (chart.hasChildren(item.account) and !has(stored, item))) {
            return .{ .refused = Refusal.rule("budget.item.account").with("account", .{ .id = item.account }) };
        }
    }
    return .{ .done = budget };
}

fn outOfRange() Refusal {
    return Refusal.validation("budget.year.range").with("min", .{ .plain = year_min }).with("max", .{ .plain = year_max });
}

fn refusalOf(before: []const Item, item: Item) ?Refusal {
    if (!item.amount.isPositive()) return Refusal.rule("budget.item.not_positive");
    if (item.amount.order(money.max_leg) == .gt) return Refusal.rule("budget.item.too_large").with("max", .{ .money = money.max_leg });
    for (before) |other| {
        if (other.month == item.month and ids.eql(other.account, item.account)) return Refusal.rule("budget.item.repeated");
    }
    return null;
}

fn has(items: []const Item, wanted: Item) bool {
    for (items) |item| {
        if (std.meta.eql(item, wanted)) return true;
    }
    return false;
}
