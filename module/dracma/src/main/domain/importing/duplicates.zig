//! The lines already in the account. Each transaction or credit given back stands for one line.
const std = @import("std");
const Allocator = std.mem.Allocator;

const documents = @import("domain/importing/document.zig");
const Document = documents.Document;
const ParsedLine = documents.ParsedLine;
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const periods = @import("domain/ledger/period.zig");
const model = @import("domain/ledger/transaction.zig");
const Transaction = model.Transaction;
const date = @import("domain/shared.zig").date;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const Money = money.Money;

/// A transaction in the account, with what its purchase legs did to the balance; one without a name has an empty one.
const Written = struct { day: date.Date, value: Money, name: []const u8 };
/// A reversal or refund in the account: a line is matched with it by day and value only.
const Credit = struct { day: date.Date, value: Money };

/// What the account has that no line of the document took yet.
pub const Seen = struct {
    written: std.ArrayList(Written) = .empty,
    credits: std.ArrayList(Credit) = .empty,

    /// Whether the line is one of those, which it then takes.
    pub fn take(self: *Seen, line: ParsedLine) bool {
        for (self.written.items, 0..) |entry, i| {
            if (!sameDay(entry.day, line.date) or !entry.value.eql(line.amount)) continue;
            if (!std.mem.eql(u8, entry.name, line.name)) continue;
            _ = self.written.swapRemove(i);
            return true;
        }
        for (self.credits.items, 0..) |entry, i| {
            if (!sameDay(entry.day, line.date) or !entry.value.eql(line.amount)) continue;
            _ = self.credits.swapRemove(i);
            return true;
        }
        return false;
    }
};

fn sameDay(a: date.Date, b: date.Date) bool {
    return date.order(a, b) == .eq;
}

/// What `account` has of the days of the document: those of its period and of its lines, as an invoice shows a purchase
/// with its own day, which may be before the cycle.
pub fn seen(ledger: *const Ledger, a: Allocator, account: Id, document: Document) Allocator.Error!Seen {
    var result: Seen = .{};
    const range = daysOf(document);
    const since = date.addMonths(range.first, -12);
    for (ledger.transactions.all()) |transaction| {
        if (valueIn(ledger, transaction, account, range)) |value| {
            const name = transaction.name orelse "";
            try result.written.append(a, .{ .day = transaction.date, .value = value, .name = name });
        }
        if (date.order(transaction.date, since) != .lt) try credits(ledger, a, &result, transaction, account);
    }
    return result;
}

/// From the first to the last day among the period and the lines.
fn daysOf(document: Document) periods.Range {
    var result: periods.Range = .{ .first = document.from, .last = document.to };
    for (document.lines) |line| {
        if (date.order(line.date, result.first) == .lt) result.first = line.date;
        if (date.order(line.date, result.last) == .gt) result.last = line.date;
    }
    return result;
}

/// What the purchase legs of the account in the period add up to; null without one.
fn valueIn(ledger: *const Ledger, transaction: Transaction, account: Id, range: periods.Range) ?Money {
    var result: ?Money = null;
    for (transaction.legs) |leg| {
        if (leg.kind != .purchase or !ids.eql(leg.account, account)) continue;
        if (!range.contains(transaction.effective(leg))) continue;
        result = (result orelse Money.zero).plus(periods.legEffect(ledger, leg));
    }
    return result;
}

fn credits(ledger: *const Ledger, a: Allocator, into: *Seen, transaction: Transaction, account: Id) Allocator.Error!void {
    for (transaction.legs) |leg| {
        if (leg.kind == .purchase or !ids.eql(leg.account, account)) continue;
        try into.credits.append(a, .{ .day = transaction.effective(leg), .value = periods.legEffect(ledger, leg) });
    }
}
