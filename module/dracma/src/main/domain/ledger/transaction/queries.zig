//! Lists over the transactions.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const model = @import("domain/ledger/transaction/types.zig");
const Transaction = model.Transaction;
const ledgers = @import("domain/ledger/types.zig");
const Ledger = ledgers.Ledger;
const ids = @import("domain/shared.zig").id;

/// The purchases in installments, the latest day of purchase first, then the last written.
pub fn installed(ledger: *const Ledger, scratch: Allocator) Allocator.Error![]const Transaction {
    var result: std.ArrayList(Transaction) = .empty;
    for (ledger.transactions.all()) |transaction| {
        if (transaction.installed()) try result.append(scratch, transaction);
    }
    std.mem.sort(Transaction, result.items, {}, newer);
    return result.items;
}

pub fn newer(_: void, a: Transaction, b: Transaction) bool {
    const order = date.order(a.date, b.date);
    if (order == .eq) return a.written > b.written;
    return order == .gt;
}

/// The month an account opens on: that of the last leg of it or of its subaccounts up to the end of the month of
/// `today`; without any, the month of `today`.
pub fn defaultMonth(ledger: *const Ledger, account: ids.Id, today: date.Date) date.YearMonth {
    const limit = date.last(date.monthOf(today));
    var latest: ?date.Date = null;
    for (ledger.transactions.all()) |transaction| {
        for (transaction.legs) |leg| {
            const day = transaction.effective(leg);
            if (!ledger.chart.within(leg.account, account) or date.order(day, limit) == .gt) continue;
            if (date.order(day, latest orelse day) != .lt) latest = day;
        }
    }
    return date.monthOf(latest orelse today);
}

/// How many transactions move the account or a subaccount of it.
pub fn count(ledger: *const Ledger, account: ids.Id) u32 {
    var result: u32 = 0;
    for (ledger.transactions.all()) |transaction| {
        for (transaction.legs) |leg| {
            if (!ledger.chart.within(leg.account, account)) continue;
            result += 1;
            break;
        }
    }
    return result;
}
