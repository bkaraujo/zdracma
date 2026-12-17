//! What is expected and used of a project, by item and by group of expense.
const std = @import("std");
const Allocator = std.mem.Allocator;

const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const periods = @import("domain/ledger/period.zig");
const queries = @import("domain/ledger/queries.zig");
const model = @import("domain/ledger/transaction.zig");
const Transaction = model.Transaction;
const Leg = model.Leg;
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const money = @import("domain/shared/money.zig");
const Money = money.Money;
const stores = @import("domain/projects/store.zig");
const Item = stores.Item;

/// `entries` counts the transactions on the item; `used` only the realized legs in expense.
pub const Line = struct { item: Item, entries: u32, used: Money };
pub const Group = struct { account: Id, expected: Money, spent: Money };

pub const Report = struct {
    /// In the order of creation.
    lines: []const Line,
    /// The groups with something expected or spent, in the order of the chart.
    groups: []const Group,
    expected: Money,
    transactions: u32,
};

pub fn report(ledger: *const Ledger, a: Allocator, project: Id) Allocator.Error!Report {
    var lines: std.ArrayList(Line) = .empty;
    var expected: Money = .zero;
    for (ledger.projects.items.values()) |item| {
        if (!ids.eql(item.project, project)) continue;
        try lines.append(a, lineOf(ledger, item));
        expected = expected.plus(item.expected);
    }
    std.mem.sort(Line, lines.items, {}, older);
    const groups = try spending(ledger, a, project, null);
    return .{ .lines = lines.items, .groups = groups, .expected = expected, .transactions = count(ledger, project) };
}

fn older(_: void, a: Line, b: Line) bool {
    return a.item.written < b.item.written;
}

fn lineOf(ledger: *const Ledger, item: Item) Line {
    var result: Line = .{ .item = item, .entries = 0, .used = .zero };
    for (ledger.transactions.all()) |transaction| {
        var found = false;
        for (transaction.legs) |leg| {
            if (!on(leg, item.id)) continue;
            found = true;
            if (periods.isRealized(transaction, leg)) result.used = result.used.plus(spentBy(ledger, leg));
        }
        result.entries += @intFromBool(found);
    }
    return result;
}

fn on(leg: Leg, item: Id) bool {
    return ids.eql(leg.item orelse return false, item);
}

/// What the leg spends: nothing out of the accounts of expense.
fn spentBy(ledger: *const Ledger, leg: Leg) Money {
    const kind = @import("domain/ledger/kind.zig");
    const flags = kind.flags(ledger.chart.get(leg.account).type);
    if (!flags.evolution or flags.revenue) return .zero;
    return if (leg.direction == .incoming) leg.amount else leg.amount.negated();
}

/// Whether the leg is on an item of the project.
fn ofProject(ledger: *const Ledger, leg: Leg, project: Id) bool {
    const item = ledger.projects.items.get(leg.item orelse return false) orelse return false;
    return ids.eql(item.project, project);
}

fn count(ledger: *const Ledger, project: Id) u32 {
    var result: u32 = 0;
    for (ledger.transactions.all()) |transaction| {
        for (transaction.legs) |leg| {
            if (!ofProject(ledger, leg, project)) continue;
            result += 1;
            break;
        }
    }
    return result;
}

/// The groups of expense of the project, of one month or of all time.
pub fn spending(ledger: *const Ledger, a: Allocator, project: Id, month: ?date.YearMonth) Allocator.Error![]const Group {
    var result: std.ArrayList(Group) = .empty;
    for (try ledger.chart.expenses(a)) |account| {
        if (!isGroup(ledger, account)) continue;
        const group: Group = .{
            .account = account,
            .expected = expectedOf(ledger, project, account),
            .spent = periods.effect(ledger, account, netOf(ledger, project, account, month)),
        };
        if (!group.expected.isZero() or !group.spent.isZero()) try result.append(a, group);
    }
    return result.items;
}

fn expectedOf(ledger: *const Ledger, project: Id, group: Id) Money {
    var total: Money = .zero;
    for (ledger.projects.items.values()) |item| {
        if (ids.eql(item.project, project) and ledger.chart.within(item.account, group)) total = total.plus(item.expected);
    }
    return total;
}

/// Incoming less outgoing of the realized legs of the project under the group.
fn netOf(ledger: *const Ledger, project: Id, group: Id, month: ?date.YearMonth) Money {
    var total: Money = .zero;
    for (ledger.transactions.all()) |transaction| {
        for (transaction.legs) |leg| {
            if (!counts(transaction, leg, month) or !ofProject(ledger, leg, project)) continue;
            total = total.plus(within(ledger, leg, group));
        }
    }
    return total;
}

fn within(ledger: *const Ledger, leg: Leg, group: Id) Money {
    if (!ledger.chart.within(leg.account, group)) return .zero;
    return if (leg.direction == .incoming) leg.amount else leg.amount.negated();
}

fn counts(transaction: Transaction, leg: Leg, month: ?date.YearMonth) bool {
    if (!periods.isRealized(transaction, leg)) return false;
    const wanted = month orelse return true;
    return date.until(wanted, date.monthOf(transaction.effective(leg))) == 0;
}

/// Whether the account is right below a root.
fn isGroup(ledger: *const Ledger, account: Id) bool {
    const found = ledger.chart.get(account);
    return ledger.chart.group(found) == found;
}

pub const Entry = struct { transaction: Transaction, value: Money };

/// The transactions on the item, by day of purchase, then text, then id.
pub fn entries(ledger: *const Ledger, a: Allocator, item: Id) Allocator.Error![]const Entry {
    var result: std.ArrayList(Entry) = .empty;
    for (ledger.transactions.all()) |transaction| {
        var value: Money = .zero;
        var found = false;
        for (transaction.legs) |leg| {
            if (!on(leg, item)) continue;
            found = true;
            value = value.plus(spentBy(ledger, leg));
        }
        if (found) try result.append(a, .{ .transaction = transaction, .value = value });
    }
    std.mem.sort(Entry, result.items, {}, before);
    return result.items;
}

fn before(_: void, a: Entry, b: Entry) bool {
    const days = date.order(a.transaction.date, b.transaction.date);
    if (days != .eq) return days == .lt;
    const texts = std.mem.order(u8, a.transaction.shown(), b.transaction.shown());
    return if (texts != .eq) texts == .lt else std.mem.lessThan(u8, &a.transaction.id, &b.transaction.id);
}
