//! What goes into and out of each account by month, by effective day, and the lines behind a value of a report.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const model = @import("domain/ledger.zig").transaction;
const Leg = model.Leg;
const Transaction = model.Transaction;
const periods = @import("domain/ledger.zig").period;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const Money = money.Money;

/// What came in and what went out, each a sum without sign.
pub const Flow = struct {
    incoming: Money = .zero,
    outgoing: Money = .zero,

    pub fn net(self: Flow) Money {
        return self.incoming.minus(self.outgoing);
    }

    pub fn add(self: *Flow, other: Flow) void {
        self.incoming = self.incoming.plus(other.incoming);
        self.outgoing = self.outgoing.plus(other.outgoing);
    }
};

/// An account, its own legs only, in a month.
pub const Key = struct { account: Id, month: date.YearMonth };

/// In the order they were first moved.
pub const Flows = std.array_hash_map.Auto(Key, Flow);

/// Only the realized legs, unless `planned`; from the totals of the storage when the ledger came with them.
pub fn flows(ledger: *const Ledger, a: Allocator, planned: bool) Allocator.Error!Flows {
    var result: Flows = .empty;
    if (ledger.totals) |totals| {
        for (totals) |total| {
            var flow: Flow = .{ .incoming = total.incoming, .outgoing = total.outgoing };
            if (planned) flow.add(.{ .incoming = total.planned_incoming, .outgoing = total.planned_outgoing });
            // A month with only planned legs.
            if (flow.incoming.isZero() and flow.outgoing.isZero()) continue;
            const slot = try result.getOrPutValue(a, .{ .account = total.account, .month = total.month }, .{});
            slot.value_ptr.add(flow);
        }
        return result;
    }
    for (ledger.transactions.all()) |transaction| {
        for (transaction.legs) |leg| {
            if (!planned and !periods.isRealized(transaction, leg)) continue;
            const key: Key = .{ .account = leg.account, .month = date.monthOf(transaction.effective(leg)) };
            const slot = try result.getOrPutValue(a, key, .{});
            slot.value_ptr.add(flowOf(leg));
        }
    }
    return result;
}

fn flowOf(leg: Leg) Flow {
    return if (leg.direction == .incoming) .{ .incoming = leg.amount } else .{ .outgoing = leg.amount };
}

/// The years of the flows of `accounts`, in order.
pub fn years(a: Allocator, moved: Flows, accounts: []const Id) Allocator.Error![]const u16 {
    var found: std.array_hash_map.Auto(u16, void) = .empty;
    for (moved.keys()) |key| {
        for (accounts) |account| {
            if (ids.eql(account, key.account)) try found.put(a, key.month.year, {});
        }
    }
    std.mem.sort(u16, found.keys(), {}, std.sort.asc(u16));
    return found.keys();
}

/// The account, with its subaccounts, and the days wanted; `planned` takes the legs only planned too.
pub const EntriesSpec = struct { account: Id, range: date.Range, planned: bool = false };

/// A transaction behind a value of a report, and what it did to the balance of the account.
pub const Entry = struct {
    transaction: Transaction,
    /// The legs of the account and of its subaccounts in the period.
    legs: []const Leg,
    value: Money,
};

/// The latest day of purchase first, then the last written.
pub fn entries(ledger: *const Ledger, a: Allocator, spec: EntriesSpec) Allocator.Error![]const Entry {
    var result: std.ArrayList(Entry) = .empty;
    for (ledger.transactions.all()) |transaction| {
        var legs: std.ArrayList(Leg) = .empty;
        var value: Money = .zero;
        for (transaction.legs) |leg| {
            if (!counts(ledger, transaction, leg, spec)) continue;
            try legs.append(a, leg);
            value = value.plus(periods.legEffect(ledger, leg));
        }
        if (legs.items.len > 0) try result.append(a, .{ .transaction = transaction, .legs = legs.items, .value = value });
    }
    std.mem.sort(Entry, result.items, {}, newer);
    return result.items;
}

fn counts(ledger: *const Ledger, transaction: Transaction, leg: Leg, spec: EntriesSpec) bool {
    if (!ledger.chart.within(leg.account, spec.account)) return false;
    if (!spec.planned and !periods.isRealized(transaction, leg)) return false;
    return spec.range.contains(transaction.effective(leg));
}

fn newer(context: void, a: Entry, b: Entry) bool {
    const queries = @import("domain/ledger.zig").transaction.queries;
    return queries.newer(context, a.transaction, b.transaction);
}
