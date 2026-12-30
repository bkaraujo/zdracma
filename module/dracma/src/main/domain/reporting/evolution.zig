//! Income and expense month by month.
const std = @import("std");
const Allocator = std.mem.Allocator;

const kind = @import("domain/ledger/kind.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const sums = @import("domain/reporting/sums.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const money = @import("domain/shared/money.zig");
const Money = money.Money;
const refusals = @import("domain/shared/refusal.zig");

/// `span` months from `first`; `planned` counts the legs only planned too, and `today` tells which months elapsed.
pub const Spec = struct { first: date.YearMonth, span: u16, planned: bool = false, today: date.Date };

/// The value of an account includes its subaccounts; the average is of the months elapsed.
pub const Row = struct { account: Id, values: []Money, total: Money = .zero, average: Money = .zero };

/// The report; the values of each row are in the same positions as `months`.
pub const Evolution = struct {
    months: []const date.YearMonth,
    /// The roots of income and expense, each followed by its descendants.
    rows: []const Row,
    /// Months up to that of today.
    elapsed: u16,
    /// Of the root of income by month: what the percentages are of.
    revenue: []const Money,
};

pub fn evolution(ledger: *const Ledger, a: Allocator, spec: Spec) Allocator.Error!refusals.Outcome(Evolution) {
    if (spec.span < 1) return .{ .refused = .validation("report.span.positive") };
    const months = try monthsFrom(a, spec.first, spec.span);
    const elapsed = elapsedOf(months, date.monthOf(spec.today));
    const rows = try rowsOf(ledger, a, spec);
    var revenue: []const Money = &.{};
    for (rows) |*row| {
        for (row.values) |value| row.total = row.total.plus(value);
        var past: Money = .zero;
        for (row.values[0..elapsed]) |value| past = past.plus(value);
        row.average = past.halfUp(elapsed);
        if (isRevenueRoot(ledger, row.account)) revenue = row.values;
    }
    return .{ .done = .{ .months = months, .rows = rows, .elapsed = elapsed, .revenue = revenue } };
}

pub fn monthsFrom(a: Allocator, first: date.YearMonth, span: u16) Allocator.Error![]const date.YearMonth {
    const result = try a.alloc(date.YearMonth, span);
    for (result, 0..) |*month, i| month.* = date.plus(first, @intCast(i));
    return result;
}

fn elapsedOf(months: []const date.YearMonth, today: date.YearMonth) u16 {
    var result: u16 = 0;
    for (months) |month| result += @intFromBool(date.until(month, today) >= 0);
    return result;
}

fn isRevenueRoot(ledger: *const Ledger, account: Id) bool {
    const found = ledger.chart.get(account);
    return found.parent == null and kind.flags(found.type).revenue;
}

/// The accounts of the roots of the chart that `wanted` takes, in depth.
pub fn accountsUnder(ledger: *const Ledger, a: Allocator, wanted: *const fn (kind.Flags) bool) Allocator.Error![]const Id {
    var roots: std.ArrayList(Id) = .empty;
    for (try ledger.chart.rootIds(a)) |root| {
        if (wanted(kind.flags(ledger.chart.get(root).type))) try roots.append(a, root);
    }
    return ledger.chart.ordered(a, roots.items);
}

fn evolves(flags: kind.Flags) bool {
    return flags.evolution;
}

fn rowsOf(ledger: *const Ledger, a: Allocator, spec: Spec) Allocator.Error![]Row {
    const accounts = try accountsUnder(ledger, a, evolves);
    const moved = try sums.flows(ledger, a, spec.planned);
    const rows = try a.alloc(Row, accounts.len);

    const periods = @import("domain/ledger/period.zig");
    for (rows, accounts) |*row, account| {
        row.* = .{ .account = account, .values = try a.alloc(Money, spec.span) };
        for (row.values, 0..) |*value, i| {
            const flow = moved.get(.{ .account = account, .month = date.plus(spec.first, @intCast(i)) }) orelse sums.Flow{};
            value.* = periods.effect(ledger, account, flow.net());
        }
    }
    rollUp(ledger, rows);
    return rows;
}

/// Adds each row to that of its parent, from the last: descendants come after.
fn rollUp(ledger: *const Ledger, rows: []Row) void {
    var left = rows.len;
    while (left > 0) {
        left -= 1;
        const parent = ledger.chart.get(rows[left].account).parent orelse continue;
        for (rows[0..left]) |*row| {
            if (ids.eql(row.account, parent)) add(row.values, rows[left].values);
        }
    }
}

fn add(into: []Money, from: []const Money) void {
    for (into, from) |*value, other| value.* = value.plus(other);
}

/// The years there is something to show of, in order.
pub fn years(ledger: *const Ledger, a: Allocator, planned: bool) Allocator.Error![]const u16 {
    return sums.years(a, try sums.flows(ledger, a, planned), try accountsUnder(ledger, a, evolves));
}
