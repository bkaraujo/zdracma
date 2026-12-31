//! What is expected and used of a project, by item and by group of expense.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const model = @import("domain/ledger.zig").transaction;
const Leg = model.Leg;
const Transaction = model.Transaction;
const periods = @import("domain/ledger.zig").period;
const queries = @import("domain/ledger.zig").transaction.queries;
const stores = @import("domain/projects/store.zig");
const Item = stores.Item;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const Money = money.Money;

/// `entries` counts the transactions on the item; `used` only the realized legs in expense.
pub const Line = struct {
    item: Item,
    entries: u32,
    used: Money,

    pub fn balance(self: Line) Money {
        return self.item.expected.minus(self.used);
    }
};

/// What the project expects and spent in an account of expense right below the root, those under it included.
pub const Group = struct {
    account: Id,
    expected: Money,
    spent: Money,

    pub fn balance(self: Group) Money {
        return self.expected.minus(self.spent);
    }
};

/// What a project expects and what it spent, all its time.
pub const Summary = struct {
    expected: Money,
    spent: Money,

    pub fn balance(self: Summary) Money {
        return self.expected.minus(self.spent);
    }
};

/// A project by item and by group of expense, all its time.
pub const Report = struct {
    /// In the order of creation.
    lines: []const Line,
    /// The groups with something expected or spent, in the order of the chart.
    groups: []const Group,
    expected: Money,
    /// How many have a leg on an item of the project.
    transactions: u32,

    /// Spent is what the groups of expense moved.
    pub fn summary(self: Report) Summary {
        var spent: Money = .zero;
        for (self.groups) |group| spent = spent.plus(group.spent);
        return .{ .expected = self.expected, .spent = spent };
    }

    /// What the items used.
    pub fn used(self: Report) Money {
        var total: Money = .zero;
        for (self.lines) |line| total = total.plus(line.used);
        return total;
    }
};

pub fn report(ledger: *const Ledger, a: Allocator, project: Id) Allocator.Error!Report {
    var lines: std.ArrayList(Line) = .empty;
    var expected: Money = .zero;
    for (ledger.projects.items.values()) |item| {
        if (!ids.eql(item.project, project)) continue;
        try lines.append(a, .{ .item = item, .entries = 0, .used = .zero });
        expected = expected.plus(item.expected);
    }
    std.mem.sort(Line, lines.items, {}, older);
    var nets: std.ArrayList(Net) = .empty;
    const transactions = try walk(ledger, a, .{ .project = project, .month = null, .lines = lines.items }, &nets);
    const groups = try groupsOf(ledger, a, project, nets.items);
    return .{ .lines = lines.items, .groups = groups, .expected = expected, .transactions = transactions };
}

fn older(_: void, a: Line, b: Line) bool {
    return a.item.written < b.item.written;
}

/// What an account moved: incoming less outgoing of the realized legs of the project on it.
const Net = struct { account: Id, value: Money };

/// What one pass over the transactions looks at: the project, the month (none: all time) and the lines to fill.
const Walk = struct { project: Id, month: ?date.YearMonth, lines: []Line };

/// One pass over the transactions: fills the lines (entries and use), adds to `nets` what each group moved and says
/// how many transactions touch the project. Before, each line, each group and the count read every transaction.
fn walk(ledger: *const Ledger, a: Allocator, asked: Walk, nets: *std.ArrayList(Net)) Allocator.Error!u32 {
    // The transaction a line counted last, so that two legs on one item count one entry.
    const last = try a.alloc(usize, asked.lines.len);
    @memset(last, std.math.maxInt(usize));
    var result: u32 = 0;
    for (ledger.transactions.all(), 0..) |transaction, index| {
        var touched = false;
        for (transaction.legs) |leg| {
            if (!ofProject(ledger, leg, asked.project)) continue;
            touched = true;
            if (lineOf(asked.lines, leg)) |at| {
                asked.lines[at].entries += @intFromBool(last[at] != index);
                last[at] = index;
                if (periods.isRealized(transaction, leg)) asked.lines[at].used = asked.lines[at].used.plus(spentBy(ledger, leg));
            }
            if (counts(transaction, leg, asked.month)) try add(a, nets, leg);
        }
        result += @intFromBool(touched);
    }
    return result;
}

/// The line of the item the leg is on, if it is listed.
fn lineOf(lines: []const Line, leg: Leg) ?usize {
    for (lines, 0..) |line, index| {
        if (on(leg, line.item.id)) return index;
    }
    return null;
}

/// Adds the leg to what its account moved.
fn add(a: Allocator, nets: *std.ArrayList(Net), leg: Leg) Allocator.Error!void {
    const value = if (leg.direction == .incoming) leg.amount else leg.amount.negated();
    for (nets.items) |*net| {
        if (!ids.eql(net.account, leg.account)) continue;
        net.value = net.value.plus(value);
        return;
    }
    try nets.append(a, .{ .account = leg.account, .value = value });
}

fn on(leg: Leg, item: Id) bool {
    return ids.eql(leg.item orelse return false, item);
}

/// What the leg spends: nothing out of the accounts of expense.
fn spentBy(ledger: *const Ledger, leg: Leg) Money {
    const kind = @import("domain/ledger.zig").kind;
    const flags = kind.flags(ledger.chart.get(leg.account).type);
    if (!flags.evolution or flags.revenue) return .zero;
    return if (leg.direction == .incoming) leg.amount else leg.amount.negated();
}

/// Whether the leg is on an item of the project.
fn ofProject(ledger: *const Ledger, leg: Leg, project: Id) bool {
    const item = ledger.projects.items.get(leg.item orelse return false) orelse return false;
    return ids.eql(item.project, project);
}

/// The groups of expense of the project, of one month or of all time.
pub fn spending(ledger: *const Ledger, a: Allocator, project: Id, month: ?date.YearMonth) Allocator.Error![]const Group {
    var nets: std.ArrayList(Net) = .empty;
    _ = try walk(ledger, a, .{ .project = project, .month = month, .lines = &.{} }, &nets);
    return groupsOf(ledger, a, project, nets.items);
}

/// The groups with something expected or spent, in the order of the chart.
fn groupsOf(ledger: *const Ledger, a: Allocator, project: Id, nets: []const Net) Allocator.Error![]const Group {
    var result: std.ArrayList(Group) = .empty;
    for (try ledger.chart.expenses(a)) |account| {
        if (!isGroup(ledger, account)) continue;
        const group: Group = .{
            .account = account,
            .expected = expectedOf(ledger, project, account),
            .spent = periods.effect(ledger, account, netOf(ledger, nets, account)),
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

/// What the accounts under the group moved.
fn netOf(ledger: *const Ledger, nets: []const Net, group: Id) Money {
    var total: Money = .zero;
    for (nets) |net| {
        if (ledger.chart.within(net.account, group)) total = total.plus(net.value);
    }
    return total;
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

/// A transaction on an item, and what its legs there spend, realized or not.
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
