//! What a credit may give back: installments of purchases paid by the account, or items of them.
const std = @import("std");
const Allocator = std.mem.Allocator;

const documents = @import("domain/importing/document.zig");
const ParsedLine = documents.ParsedLine;
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const model = @import("domain/ledger/transaction.zig");
const Leg = model.Leg;
const Transaction = model.Transaction;
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const money = @import("domain/shared/money.zig");

/// An installment whole (`item` null) or an item of it.
pub const Target = struct {
    purchase: Id,
    installment: u16,
    item: ?[]const u8 = null,
    /// The day the leg paid counts.
    day: date.Date,

    pub fn same(self: Target, other: Target) bool {
        if (!ids.eql(self.purchase, other.purchase) or self.installment != other.installment) return false;
        return std.mem.eql(u8, self.item orelse "", other.item orelse "");
    }
};

/// The search for the targets of `credit`, a value that came into `account`.
const Draft = struct {
    ledger: *const Ledger,
    a: Allocator,
    account: Id,
    credit: money.Money,
    found: std.ArrayList(Target) = .empty,
};

/// The targets of `line`, a credit in `account`: whole installments first, then the latest day.
pub fn targetsOf(ledger: *const Ledger, a: Allocator, account: Id, line: ParsedLine) Allocator.Error![]const Target {
    var draft: Draft = .{ .ledger = ledger, .a = a, .account = account, .credit = line.amount };
    const since = date.addMonths(line.date, -12);

    const periods = @import("domain/ledger/period.zig");
    const range: periods.Range = .{ .first = since, .last = line.date };
    for (ledger.transactions.all()) |transaction| {
        if (range.contains(transaction.date)) try collect(&draft, transaction);
    }
    std.mem.sort(Target, draft.found.items, {}, before);
    return draft.found.items;
}

fn before(_: void, a: Target, b: Target) bool {
    const whole = a.item == null;
    if (whole != (b.item == null)) return whole;
    return date.order(a.day, b.day) == .gt;
}

/// Nothing of a purchase of an archived project, nor of one the credit would give back more than was paid.
fn collect(draft: *Draft, transaction: Transaction) Allocator.Error!void {
    if (draft.ledger.projects.touchesArchived(transaction)) return;
    if (transaction.givenBack() + draft.credit.cents > transaction.amount().cents) return;
    for (transaction.legs) |paid| {
        if (!pays(draft, transaction, paid)) continue;
        if (itemsTotal(draft, transaction, paid.number()).eql(draft.credit)) {
            try add(draft, transaction, paid, null);
        } else {
            try collectItems(draft, transaction, paid);
        }
    }
}

/// A leg of the purchase leaving the account, of an installment not reversed.
fn pays(draft: *const Draft, transaction: Transaction, leg: Leg) bool {
    if (leg.kind != .purchase or leg.direction != .outgoing) return false;
    return ids.eql(leg.account, draft.account) and !transaction.reversed(leg.number());
}

/// Whether the leg is an item of the installment: into an account other than the one that pays.
fn isItem(draft: *const Draft, leg: Leg, number: u16) bool {
    if (leg.kind != .purchase or leg.direction != .incoming) return false;
    return leg.number() == number and !ids.eql(leg.account, draft.account);
}

fn itemsTotal(draft: *const Draft, transaction: Transaction, number: u16) money.Money {
    var total: money.Money = .zero;
    for (transaction.legs) |leg| {
        if (isItem(draft, leg, number)) total = total.plus(leg.amount);
    }
    return total;
}

fn collectItems(draft: *Draft, transaction: Transaction, paid: Leg) Allocator.Error!void {
    for (transaction.legs) |leg| {
        if (!isItem(draft, leg, paid.number()) or leg.amount.order(draft.credit) == .lt) continue;
        try add(draft, transaction, paid, leg.memo orelse continue);
    }
}

/// Once per installment and item.
fn add(draft: *Draft, transaction: Transaction, paid: Leg, item: ?[]const u8) Allocator.Error!void {
    const target: Target = .{ .purchase = transaction.id, .installment = paid.number(), .item = item, .day = transaction.effective(paid) };
    for (draft.found.items) |other| {
        if (other.same(target)) return;
    }
    try draft.found.append(draft.a, target);
}
