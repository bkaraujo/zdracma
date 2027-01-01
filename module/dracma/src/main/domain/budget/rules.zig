//! What a budget may have: the years, the accounts and the amounts.
const std = @import("std");

const budgets = @import("domain/ledger.zig").budgets;
const Budget = budgets.Budget;
const Item = budgets.Item;
const charts = @import("domain/ledger.zig").chart;
const Limit = @import("domain/shared.zig").limit.Limit;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

/// The years a budget may be of.
pub const budget_year = Limit.of(.{ .id = "budget.year", .min = 1900, .max = 9999 });

pub const year_min = budget_year.min;

pub const year_max = budget_year.max;

/// Only decides; `Budgets.put` writes. `stored` is what the year has: what it plans for an account that got subaccounts
/// later may stay as it is, else no other value of the year could be saved.
pub fn save(chart: *const charts.Chart, stored: []const Item, budget: Budget) refusals.Outcome(Budget) {
    if (!budget_year.holds(budget.year)) return .{ .refused = outOfRange() };
    for (budget.items, 0..) |item, i| {
        if (refusalOf(budget.items[0..i], item)) |refused| return .{ .refused = refused };
        if (!budgets.plans(chart, item.account) or (chart.hasChildren(item.account) and !has(stored, item))) {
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

    const money = @import("domain/shared.zig").money;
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
