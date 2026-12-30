//! The legs of a period, what a leg does to a balance, and what a scope of accounts held before a day.
const std = @import("std");
const Allocator = std.mem.Allocator;

const charts = @import("domain/ledger/chart.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const model = @import("domain/ledger/transaction.zig");
const Leg = model.Leg;
const Transaction = model.Transaction;
const date = @import("domain/shared/date.zig");
const Date = date.Date;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const money = @import("domain/shared/money.zig");
const Money = money.Money;

/// The days from `first` to `last`, both included.
pub const Range = struct {
    first: Date,
    last: Date,

    pub fn contains(self: Range, day: Date) bool {
        return date.order(day, self.first) != .lt and date.order(day, self.last) != .gt;
    }
};

/// What the realized legs add up to and, apart from it, what the ones only planned do.
pub const Balances = struct { realized: Money = .zero, planned: Money = .zero };

/// What `net`, incoming less outgoing, does to the balance of `account`: inverted in income and equity.
pub fn effect(ledger: *const Ledger, account: Id, net: Money) Money {
    const found = ledger.chart.get(account);

    const kind = @import("domain/ledger/kind.zig");
    return if (kind.flags(ledger.chart.accounting(found)).reversed) net.negated() else net;
}

pub fn legEffect(ledger: *const Ledger, leg: Leg) Money {
    return effect(ledger, leg.account, if (leg.direction == .incoming) leg.amount else leg.amount.negated());
}

/// A written leg has its mark; one without follows the transaction.
pub fn isRealized(transaction: Transaction, leg: Leg) bool {
    return leg.realized orelse transaction.realized;
}

/// The legs of `transaction` that count in `range`.
pub fn legs(scratch: Allocator, transaction: Transaction, range: Range) Allocator.Error![]const Leg {
    var result: std.ArrayList(Leg) = .empty;
    for (transaction.legs) |leg| {
        if (range.contains(transaction.effective(leg))) try result.append(scratch, leg);
    }
    return result.items;
}

/// The accounts of a scope: each one of the chart that is one of the scope or under one, found once, so that asking for
/// an account costs a lookup and not a walk up the tree.
pub const Members = std.AutoHashMapUnmanaged(Id, void);

pub fn membersOf(a: Allocator, chart: *const charts.Chart, scope: []const Id) Allocator.Error!Members {
    var result: Members = .empty;
    for (chart.accounts.keys()) |id| {
        if (within(chart, scope, id)) try result.put(a, id, {});
    }
    return result;
}

/// What the legs of the `members` with an effective day before `day` add up to: each leg counts once, even under two
/// accounts of the scope. With `Ledger.totals`, what they held as the month of `day` began comes from them, and only the
/// legs of that month before `day` are added.
pub fn openingOf(ledger: *const Ledger, members: *const Members, day: Date) Balances {
    var result: Balances = .{};
    const month = date.monthOf(day);
    if (ledger.totals) |totals| {
        var each = members.keyIterator();
        while (each.next()) |account| {
            const held = heldBefore(totals, account.*, month);
            result.realized = result.realized.plus(effect(ledger, account.*, held.realized));
            result.planned = result.planned.plus(effect(ledger, account.*, held.planned));
        }
    }
    for (ledger.transactions.all()) |transaction| {
        for (transaction.legs) |leg| {
            const counted = transaction.effective(leg);
            if (!members.contains(leg.account) or date.order(counted, day) != .lt) continue;
            if (ledger.totals != null and date.order(counted, date.first(month)) == .lt) continue;
            const total = if (isRealized(transaction, leg)) &result.realized else &result.planned;
            total.* = total.plus(legEffect(ledger, leg));
        }
    }
    return result;
}

/// Whether `account` is one of `scope` or under one.
pub fn within(chart: *const charts.Chart, scope: []const Id, account: Id) bool {
    for (scope) |each| {
        if (chart.within(account, each)) return true;
    }
    return false;
}

/// What `account` held as `month` begins, incoming less outgoing, from the last of `totals` before it.
pub fn heldBefore(totals: []const ledgers.MonthTotal, account: Id, month: date.YearMonth) Balances {
    var last: ?ledgers.MonthTotal = null;
    for (totals) |total| {
        if (!ids.eql(total.account, account) or date.until(total.month, month) <= 0) continue;
        if (last) |found| if (date.until(found.month, total.month) < 0) continue;
        last = total;
    }
    const found = last orelse return .{};
    return .{ .realized = found.balance, .planned = found.balance_planned.minus(found.balance) };
}
