//! The types of `reporting/sums`. Their methods are in `flows.zig`.
const std = @import("std");

const date = @import("commons/time.zig").date;
const model = @import("domain/ledger.zig").transaction;
const Leg = model.Leg;
const Transaction = model.Transaction;
const flows_of = @import("domain/reporting/sums/flows.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const Money = money.Money;

/// What came in and what went out, each a sum without sign.
pub const Flow = struct {
    incoming: Money = .zero,
    outgoing: Money = .zero,

    pub const net = flows_of.net;
    pub const add = flows_of.add;
};

/// An account, its own legs only, in a month.
pub const Key = struct { account: Id, month: date.YearMonth };

/// In the order they were first moved.
pub const Flows = std.array_hash_map.Auto(Key, Flow);

/// The account, with its subaccounts, and the days wanted; `planned` takes the legs only planned too.
pub const EntriesSpec = struct { account: Id, range: date.Range, planned: bool = false };

/// A transaction behind a value of a report, and what it did to the balance of the account.
pub const Entry = struct {
    transaction: Transaction,
    /// The legs of the account and of its subaccounts in the period.
    legs: []const Leg,
    value: Money,
};
