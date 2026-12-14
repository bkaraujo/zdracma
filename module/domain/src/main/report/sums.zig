//! What goes into and out of each account by month, by effective day, and the lines behind a value of a report.
const std = @import("std");
const ids = @import("id.zig");
const money = @import("money.zig");
const date = @import("date.zig");
const model = @import("accounting/transaction.zig");
const ledgers = @import("accounting/ledger.zig");
const periods = @import("accounting/period.zig");
const queries = @import("accounting/queries.zig");
const Allocator = std.mem.Allocator;
const Id = ids.Id;
const Cents = money.Cents;
const Ledger = ledgers.Ledger;
const Transaction = model.Transaction;
const Leg = model.Leg;

pub const Flow = struct {
    incoming: Cents = 0,
    outgoing: Cents = 0,

    pub fn net(self: Flow) Cents {
        return self.incoming - self.outgoing;
    }

    pub fn add(self: *Flow, other: Flow) void {
        self.incoming += other.incoming;
        self.outgoing += other.outgoing;
    }
};

pub const Key = struct { account: Id, month: date.YearMonth };

/// In the order they were first moved.
pub const Flows = std.array_hash_map.Auto(Key, Flow);

/// Only the realized legs, unless `planned`.
pub fn flows(ledger: *const Ledger, a: Allocator, planned: bool) Allocator.Error!Flows {
    var result: Flows = .empty;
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

pub const EntriesSpec = struct { account: Id, range: periods.Range, planned: bool = false };

pub const Entry = struct {
    transaction: Transaction,
    /// The legs of the account and of its subaccounts in the period.
    legs: []const Leg,
    value: Cents,
};

/// The latest day of purchase first, then the last written.
pub fn entries(ledger: *const Ledger, a: Allocator, spec: EntriesSpec) Allocator.Error![]const Entry {
    var result: std.ArrayList(Entry) = .empty;
    for (ledger.transactions.all()) |transaction| {
        var legs: std.ArrayList(Leg) = .empty;
        var value: Cents = 0;
        for (transaction.legs) |leg| {
            if (!counts(ledger, transaction, leg, spec)) continue;
            try legs.append(a, leg);
            value += periods.legEffect(ledger, leg);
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
    return queries.newer(context, a.transaction, b.transaction);
}
