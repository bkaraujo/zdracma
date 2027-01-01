//! The methods of `Budgets`: reading and replacing a year, and moving what is planned for an account to another.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("domain/ledger/budgets/types.zig");
const Budget = types.Budget;
const Budgets = types.Budgets;
const Item = types.Item;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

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

fn contains(accounts: []const Id, account: Id) bool {
    for (accounts) |each| {
        if (ids.eql(each, account)) return true;
    }
    return false;
}

/// Sums `moved` into the items of `into`, up to the greatest amount.
fn add(scratch: Allocator, items: *std.ArrayList(Item), moved: []const Item, into: Id) Allocator.Error!void {
    const money = @import("domain/shared.zig").money;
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
