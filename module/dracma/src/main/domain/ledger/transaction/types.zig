//! The types of `ledger/transaction`: a transaction, its legs and the list of them of a ledger. The functions are in the
//! other files of the directory; a type names the ones that are its methods.
const std = @import("std");

const date = @import("commons/time.zig").date;
const derived = @import("domain/ledger/transaction/derived.zig");
const single = @import("domain/ledger/transaction/leg.zig");
const store = @import("domain/ledger/transaction/store.zig");
const Id = @import("domain/shared.zig").id.Id;
const Money = @import("domain/shared.zig").money.Money;

/// Whether the value comes into the account of the leg or goes out of it.
pub const Direction = enum {
    incoming,
    outgoing,

    pub const opposite = single.opposite;
};

/// `flg_reversal` 0, 1 and 2 of the Java.
pub const LegKind = enum { purchase, reversal, refund };

/// What a transaction does to one account.
pub const Leg = struct {
    id: Id,
    account: Id,
    direction: Direction,
    /// Positive.
    amount: Money,
    /// Null for what is paid at once, and for refunds.
    installment: ?u16 = null,
    /// The day it counts; null follows the date of the transaction and the installment (`Transaction.effective`).
    due: ?date.Date = null,
    /// Null in what is sent: the mark of the leg it replaces, or of the transaction. Written legs have it.
    realized: ?bool = null,
    kind: LegKind = .purchase,
    memo: ?[]const u8 = null,
    /// The item of a project the leg is on.
    item: ?Id = null,

    pub const number = single.number;
    pub const reversedOn = single.reversedOn;
    pub const refundOf = single.refundOf;
};

/// How much was undone: nothing, a part, or every installment reversed.
pub const Status = enum { none, partial, whole };

/// A purchase or any other move of value between accounts, with the legs that undo it.
pub const Transaction = struct {
    id: Id,
    /// Order of the first writing.
    written: u64 = 0,
    name: ?[]const u8 = null,
    description: ?[]const u8 = null,
    note: ?[]const u8 = null,
    date: date.Date,
    installments: u16 = 1,
    realized: bool = true,
    legs: []const Leg,

    pub const shown = derived.shown;
    pub const installed = derived.installed;
    pub const effective = derived.effective;
    pub const amount = derived.amount;
    pub const givenBack = derived.givenBack;
    pub const overBack = derived.overBack;
    pub const namelessRefund = derived.namelessRefund;
    pub const reversed = derived.reversed;
    pub const status = derived.status;
    pub const only = derived.only;
};

/// The transactions of a ledger, by id and in the order of writing. It owns their texts and legs. What `find` and `all`
/// answer is valid until the next `put` or `remove`.
pub const Transactions = struct {
    /// What is replaced stays until `deinit`.
    arena: std.heap.ArenaAllocator,
    items: std.array_hash_map.Auto(Id, Transaction) = .empty,
    /// The greatest order given to a transaction (`Transaction.written`).
    writes: u64 = 0,

    pub const init = store.init;
    pub const deinit = store.deinit;
    pub const find = store.find;
    pub const all = store.all;
    pub const put = store.put;
    pub const remove = store.remove;
};
