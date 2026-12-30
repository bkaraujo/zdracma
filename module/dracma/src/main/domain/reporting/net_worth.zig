//! Assets and liabilities month by month, only the realized. A liability is read as a debt.
const std = @import("std");
const Allocator = std.mem.Allocator;

const kind = @import("domain/ledger/kind.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const periods = @import("domain/ledger/period.zig");
const model = @import("domain/ledger/transaction.zig");
const evolution = @import("domain/reporting/evolution.zig");
const sums = @import("domain/reporting/sums.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const money = @import("domain/shared/money.zig");
const Money = money.Money;
const refusals = @import("domain/shared/refusal.zig");

/// `raised` is what made the asset or the debt grow, `amortized` what made it shrink.
pub const Month = struct { previous: Money, raised: Money, amortized: Money, balance: Money };

/// An asset or a liability month by month, its subaccounts included; what a liability owes is positive.
pub const Row = struct {
    account: Id,
    liability: bool,
    months: []const Month,
    /// From the balance of the first month to that of the last.
    variation: Money,
};

/// The report: the roots of assets and liabilities, each followed by its descendants.
pub const NetWorth = struct {
    months: []const date.YearMonth,
    rows: []const Row,
    /// Assets less liabilities before the first month, and at the end of each.
    previous: Money,
    worth: []const Money,
};

/// What came before the first month, and what moved in each.
const Moved = struct { before: Money = .zero, months: []sums.Flow };

pub fn netWorth(ledger: *const Ledger, a: Allocator, first: date.YearMonth, span: u16) Allocator.Error!refusals.Outcome(NetWorth) {
    if (span < 1) return .{ .refused = .validation("report.span.positive") };
    const accounts = try evolution.accountsUnder(ledger, a, onBalance);
    const moved = try movedOf(ledger, a, accounts, .{ .first = first, .span = span });
    rollUp(ledger, accounts, moved);
    const rows = try a.alloc(Row, accounts.len);
    for (rows, accounts, moved) |*row, account, flows| row.* = try rowOf(ledger, a, account, flows);
    var result: NetWorth = .{ .months = try evolution.monthsFrom(a, first, span), .rows = rows, .previous = .zero, .worth = &.{} };
    const worth = try a.alloc(Money, span);
    @memset(worth, .zero);
    for (rows) |row| {
        if (ledger.chart.get(row.account).parent != null) continue;
        // The balance of a liability is already negative in its sum.
        result.previous = result.previous.plus(signed(row, row.months[0].previous));
        for (worth, row.months) |*total, month| total.* = total.plus(signed(row, month.balance));
    }
    result.worth = worth;
    return .{ .done = result };
}

fn signed(row: Row, value: Money) Money {
    return if (row.liability) value.negated() else value;
}

fn onBalance(flags: kind.Flags) bool {
    return flags.balance_sheet;
}

/// `span` months from `first`.
const Period = struct { first: date.YearMonth, span: u16 };

fn movedOf(ledger: *const Ledger, a: Allocator, accounts: []const Id, period: Period) Allocator.Error![]Moved {
    const flows = try sums.flows(ledger, a, false);
    const result = try a.alloc(Moved, accounts.len);
    for (result, accounts) |*moved, account| {
        moved.* = .{ .months = try a.alloc(sums.Flow, period.span) };
        @memset(moved.months, .{});
        for (flows.keys(), flows.values()) |key, flow| {
            if (ids.eql(key.account, account)) place(moved, date.until(period.first, key.month), flow);
        }
        // Kept by the storage: not all that came before was read.
        if (ledger.totals) |totals| moved.before = periods.heldBefore(totals, account, period.first).realized;
    }
    return result;
}

/// What is after the period is left out.
fn place(moved: *Moved, month: i32, flow: sums.Flow) void {
    if (month < 0) {
        moved.before = moved.before.plus(flow.net());
    } else if (month < moved.months.len) {
        moved.months[@intCast(month)].add(flow);
    }
}

fn rollUp(ledger: *const Ledger, accounts: []const Id, moved: []Moved) void {
    var left = accounts.len;
    while (left > 0) {
        left -= 1;
        const parent = ledger.chart.get(accounts[left]).parent orelse continue;
        for (accounts[0..left], moved[0..left]) |account, *into| {
            if (ids.eql(account, parent)) add(into, moved[left]);
        }
    }
}

fn add(into: *Moved, from: Moved) void {
    into.before = into.before.plus(from.before);
    for (into.months, from.months) |*flow, other| flow.add(other);
}

fn rowOf(ledger: *const Ledger, a: Allocator, account: Id, moved: Moved) Allocator.Error!Row {
    const root = ledger.chart.rootOf(ledger.chart.get(account));
    const liability = root.type == .liability;
    const months = try a.alloc(Month, moved.months.len);
    var balance = moved.before;
    for (months, moved.months) |*month, flow| {
        const previous = balance;
        balance = balance.plus(flow.net());
        month.* = if (liability)
            .{ .previous = previous.negated(), .raised = flow.outgoing, .amortized = flow.incoming, .balance = balance.negated() }
        else
            .{ .previous = previous, .raised = flow.incoming, .amortized = flow.outgoing, .balance = balance };
    }
    const variation = months[months.len - 1].balance.minus(months[0].balance);
    return .{ .account = account, .liability = liability, .months = months, .variation = variation };
}

/// The years there is something to show of, in order.
pub fn years(ledger: *const Ledger, a: Allocator) Allocator.Error![]const u16 {
    return sums.years(a, try sums.flows(ledger, a, false), try evolution.accountsUnder(ledger, a, onBalance));
}

/// A transaction of an account in a period of the report, with what its realized legs there moved.
pub const Line = struct {
    transaction: model.Transaction,
    /// As the statement of the account reads it.
    value: Money,
    /// The accounts of its legs of the period outside the account.
    counterparts: []const Id,
};

/// The account, with its subaccounts, and the days whose transactions are listed.
pub const LinesSpec = struct { account: Id, range: periods.Range };

/// The realized transactions of the account and of its subaccounts in the period, the latest first; a transaction with only
/// planned legs there is out.
pub fn lines(ledger: *const Ledger, a: Allocator, spec: LinesSpec) Allocator.Error![]const Line {
    const found = try sums.entries(ledger, a, .{ .account = spec.account, .range = spec.range });
    const result = try a.alloc(Line, found.len);
    for (result, found) |*line, entry| {
        var others: std.ArrayList(Id) = .empty;
        for (try periods.legs(a, entry.transaction, spec.range)) |leg| {
            if (ledger.chart.within(leg.account, spec.account)) continue;
            if (!contains(others.items, leg.account)) try others.append(a, leg.account);
        }
        line.* = .{ .transaction = entry.transaction, .value = entry.value, .counterparts = others.items };
    }
    return result;
}

fn contains(found: []const Id, id: Id) bool {
    for (found) |other| {
        if (ids.eql(other, id)) return true;
    }
    return false;
}
