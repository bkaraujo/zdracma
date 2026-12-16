//! The money that came into and went out of the accounts of money (bank and cash), month by month, only the realized:
//! a card's purchase counts when its invoice is paid, and a move between two accounts of money counts as neither.
const std = @import("std");
const ids = @import("id.zig");
const money = @import("money.zig");
const date = @import("date.zig");
const ledgers = @import("accounting/ledger.zig");
const model = @import("accounting/transaction.zig");
const sums = @import("report/sums.zig");
const Allocator = std.mem.Allocator;
const Id = ids.Id;
const Money = money.Money;
const Ledger = ledgers.Ledger;
const Transaction = model.Transaction;

/// The months up to `last`, `span` of them.
pub const Spec = struct { last: date.YearMonth, span: u16 };

/// What one transaction moved in the money of one month: positive came in, negative went out.
pub const Line = struct {
    transaction: Transaction,
    /// The first of its legs of money in the month.
    day: date.Date,
    account: Id,
    /// The first account of its legs that is not of money: a line that moved something has one.
    other: Id,
    value: Money,
};

pub const CashFlow = struct {
    months: []const date.YearMonth,
    flows: []const sums.Flow,
    total: sums.Flow,
    /// The latest day first, then the last written.
    lines: []const Line,
};

pub fn cashFlow(ledger: *const Ledger, a: Allocator, spec: Spec) Allocator.Error!CashFlow {
    const first = date.plus(spec.last, 1 - @as(i32, spec.span));
    const months = try a.alloc(date.YearMonth, spec.span);
    for (months, 0..) |*month, index| month.* = date.plus(first, @intCast(index));
    const flows = try a.alloc(sums.Flow, spec.span);
    @memset(flows, .{});
    var lines: std.ArrayList(Line) = .empty;
    for (ledger.transactions.all()) |transaction| {
        const found = try linesOf(ledger, a, transaction, first, spec.span);
        for (found) |line| {
            const index: usize = @intCast(date.until(first, date.monthOf(line.day)));
            flows[index].add(flowOf(line.value));
        }
        try lines.appendSlice(a, found);
    }
    std.mem.sort(Line, lines.items, {}, later);
    var total: sums.Flow = .{};
    for (flows) |flow| total.add(flow);
    return .{ .months = months, .flows = flows, .total = total, .lines = lines.items };
}

fn flowOf(value: Money) sums.Flow {
    return if (value.cents > 0) .{ .incoming = value } else .{ .outgoing = .{ .cents = -value.cents } };
}

/// The latest day first, then the last written.
fn later(_: void, left: Line, right: Line) bool {
    return switch (date.order(left.day, right.day)) {
        .gt => true,
        .lt => false,
        .eq => left.transaction.written > right.transaction.written,
    };
}

pub fn isMoney(ledger: *const Ledger, account: Id) bool {
    const found = ledger.chart.get(account);
    return found.type == .bank or found.type == .cash;
}

/// One line for each month of the window where its legs of money moved something.
// parameters: 5
fn linesOf(ledger: *const Ledger, a: Allocator, transaction: Transaction, first: date.YearMonth, span: u16) Allocator.Error![]const Line {
    var lines: std.ArrayList(Line) = .empty;
    const other = otherOf(ledger, transaction);
    for (transaction.legs) |leg| {
        const day = counted(ledger, transaction, leg, first, span) orelse continue;
        const signed: Money = if (leg.direction == .incoming) leg.amount else .{ .cents = -leg.amount.cents };
        if (lineIn(lines.items, date.monthOf(day))) |line| {
            line.value = line.value.plus(signed);
        } else try lines.append(a, .{ .transaction = transaction, .day = day, .account = leg.account, .other = other, .value = signed });
    }
    return moved(lines.items);
}

/// The day of a realized leg of money in the window.
// parameters: 5
fn counted(ledger: *const Ledger, transaction: Transaction, leg: model.Leg, first: date.YearMonth, span: u16) ?date.Date {
    const periods = @import("accounting/period.zig");
    if (!isMoney(ledger, leg.account) or !periods.isRealized(transaction, leg)) return null;
    const day = transaction.effective(leg);
    const index = date.until(first, date.monthOf(day));
    return if (index < 0 or index >= span) null else day;
}

/// The lines that moved something, in their order.
fn moved(lines: []Line) []const Line {
    var kept: usize = 0;
    for (lines) |line| {
        if (line.value.cents == 0) continue;
        lines[kept] = line;
        kept += 1;
    }
    return lines[0..kept];
}

fn lineIn(lines: []Line, month: date.YearMonth) ?*Line {
    for (lines) |*line| {
        if (date.until(date.monthOf(line.day), month) == 0) return line;
    }
    return null;
}

/// The first leg's account when all are of money: such a transaction moves nothing in the sum.
fn otherOf(ledger: *const Ledger, transaction: Transaction) Id {
    for (transaction.legs) |leg| {
        if (!isMoney(ledger, leg.account)) return leg.account;
    }
    return transaction.legs[0].account;
}
