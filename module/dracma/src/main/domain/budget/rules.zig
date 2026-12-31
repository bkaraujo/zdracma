//! The functions of `budget`: what a budget may plan, and the years of a ledger.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("domain/budget/types.zig");
const Budget = types.Budget;
const Budgets = types.Budgets;
const Item = types.Item;
const charts = @import("domain/ledger.zig").chart;
const Limit = @import("domain/shared.zig").limit.Limit;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

/// The years a budget may be of.
pub const budget_year = Limit.of(.{ .id = "budget.year", .min = 1900, .max = 9999 });

pub const year_min = budget_year.min;

pub const year_max = budget_year.max;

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

    const kind = @import("domain/ledger.zig").kind;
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

pub fn rebaseYear(self: *Budgets, scratch: Allocator, year: u16, accounts: []const Id, into: ?Id) Allocator.Error!void {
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
