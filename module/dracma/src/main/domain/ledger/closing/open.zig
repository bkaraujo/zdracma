//! What counts up to the end of the month closed, and the days a transaction may have.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const model = @import("domain/ledger/transaction/types.zig");
const Leg = model.Leg;
const Transaction = model.Transaction;
const ledgers = @import("domain/ledger/types.zig");
const Ledger = ledgers.Ledger;
const refusal = @import("domain/shared.zig").refusal;
const Refusal = refusal.Refusal;

/// A ledger closes up to a month of the calendar, of the years 1 to 9999; none opens it all.
pub fn periodRefusal(period: ?date.YearMonth) ?Refusal {
    const month = period orelse return null;
    return if (date.validMonth(month)) null else Refusal.validation("ledger.period.range");
}

/// The day of the transaction, and that of each leg, are of the years 1 to 9999: one past them could not be read again.
pub fn daysRefusal(transaction: Transaction) ?Refusal {
    const refused = Refusal.validation("transaction.date.range");
    if (!date.valid(transaction.date)) return refused;
    for (transaction.legs) |leg| {
        if (!date.valid(transaction.effective(leg))) return refused;
    }
    return null;
}

/// Refused up to the end of the month closed.
pub fn openDay(ledger: *const Ledger, day: date.Date) ?Refusal {
    return if (ledger.isClosed(day)) closedRefusal(ledger) else null;
}

/// Refused when a leg counts up to the end of the month closed.
pub fn open(ledger: *const Ledger, transaction: Transaction) ?Refusal {
    for (transaction.legs) |leg| {
        if (ledger.isClosed(transaction.effective(leg))) return closedRefusal(ledger);
    }
    return null;
}

/// Only for a ledger with a month closed.
// unwraps: 1
pub fn closedRefusal(ledger: *const Ledger) Refusal {
    const month = ledger.closed.?;
    return Refusal.rule("ledger.closed").with("year", .{ .plain = month.year }).with("month", .{ .code = month.month });
}

/// The legs that count up to the end of the month closed, on the days `transaction` itself gives them.
pub fn closedLegs(ledger: *const Ledger, scratch: Allocator, transaction: Transaction) Allocator.Error![]const Leg {
    var result: std.ArrayList(Leg) = .empty;
    for (transaction.legs) |leg| {
        if (ledger.isClosed(transaction.effective(leg))) try result.append(scratch, leg);
    }
    return result.items;
}
