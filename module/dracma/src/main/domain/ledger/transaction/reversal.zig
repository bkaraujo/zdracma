//! Reversals of whole installments and refunds of items. It only decides, as `creation.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const closing = @import("domain/ledger/closing.zig");
const model = @import("domain/ledger/transaction/types.zig");
const Leg = model.Leg;
const Transaction = model.Transaction;
const ledgers = @import("domain/ledger/types.zig");
const Ledger = ledgers.Ledger;
const ids = @import("domain/shared.zig").id;
const money = @import("domain/shared.zig").money;
const refusal = @import("domain/shared.zig").refusal;
const Refusal = refusal.Refusal;

const Outcome = refusal.Outcome(Transaction);

/// An installment (zero for what is paid at once) and the day of the credit.
pub const Day = struct { installment: u16, day: date.Date };
/// What is given back of an item, named by the memo of its leg, and the day of the credit.
pub const Refund = struct { item: []const u8, amount: money.Money, day: date.Date };

/// All the reversals and refunds there are after the change; empty undoes them.
pub const ReverseSpec = struct { id: ids.Id, days: []const Day = &.{}, refunds: []const Refund = &.{}, source: ids.Source };

/// The reversals and refunds `stored` has, as a spec keeps them: to add one or drop one, send them changed.
pub const Kept = struct { days: []const Day, refunds: []const Refund };

pub fn kept(scratch: Allocator, stored: Transaction) Allocator.Error!Kept {
    var days: std.ArrayList(Day) = .empty;
    var refunds: std.ArrayList(Refund) = .empty;
    for (stored.legs) |leg| {
        switch (leg.kind) {
            .purchase => {},
            .reversal => if (!dayOf(days.items, leg.number())) {
                try days.append(scratch, .{ .installment = leg.number(), .day = stored.effective(leg) });
            },
            // The item's leg, which went in and now goes out, has the memo the refund names. One without it, written
            // before that was refused, names no item: it is kept so, and refused, never dropped in silence.
            .refund => if (leg.direction == .outgoing) {
                const item = leg.memo orelse "";
                try refunds.append(scratch, .{ .item = item, .amount = leg.amount, .day = stored.effective(leg) });
            },
        }
    }
    return .{ .days = days.items, .refunds = refunds.items };
}

fn dayOf(days: []const Day, installment: u16) bool {
    for (days) |day| {
        if (day.installment == installment) return true;
    }
    return false;
}

/// The transaction being written again: the legs of the purchase and, after them, the reversals and refunds.
const Draft = struct {
    scratch: Allocator,
    purchase: []const Leg,
    /// The stored ones not claimed yet, so that the same one is kept.
    stored: std.ArrayList(Leg),
    legs: std.ArrayList(Leg),
    source: ids.Source,

    /// Writes `leg`, or the stored one that moves the same.
    fn add(self: *Draft, leg: Leg) Allocator.Error!void {
        for (self.stored.items, 0..) |old, i| {
            if (!closing.sameMovement(old, leg)) continue;
            try self.legs.append(self.scratch, self.stored.orderedRemove(i));
            return;
        }
        try self.legs.append(self.scratch, leg);
    }
};

pub fn reverse(ledger: *const Ledger, scratch: Allocator, spec: ReverseSpec) Allocator.Error!Outcome {
    const creation = @import("domain/ledger/transaction/creation.zig");
    const stored = ledger.transactions.find(spec.id) orelse return .{ .refused = creation.missing(spec.id) };
    return reversed(ledger, scratch, stored.*, spec);
}

/// As `reverse`, over `stored`, which may be not written yet.
pub fn reversed(ledger: *const Ledger, scratch: Allocator, stored: Transaction, spec: ReverseSpec) Allocator.Error!Outcome {
    var draft: Draft = .{
        .scratch = scratch,
        .purchase = try stored.only(scratch, .purchase),
        .stored = .empty,
        .legs = .empty,
        .source = spec.source,
    };
    for (stored.legs) |leg| {
        if (leg.kind != .purchase) try draft.stored.append(scratch, leg);
    }
    try draft.legs.appendSlice(scratch, draft.purchase);
    if (ledger.projects.touchesArchived(stored)) return .{ .refused = Refusal.rule("project.archived") };
    if (try installmentsOf(&draft, spec.days)) |refused| return .{ .refused = refused };
    if (try refundsOf(&draft, stored.amount(), spec.refunds)) |refused| return .{ .refused = refused };
    var updated = stored;
    updated.legs = draft.legs.items;
    if (closing.daysRefusal(updated)) |refused| return .{ .refused = refused };
    if (closing.allowReverse(ledger, stored, updated)) |refused| return .{ .refused = refused };

    const marks = @import("domain/ledger/transaction/marks.zig");
    return .{ .done = try marks.resolve(scratch, stored, updated) };
}

fn installmentsOf(draft: *Draft, days: []const Day) Allocator.Error!?Refusal {
    const sorted = try draft.scratch.dupe(Day, days);
    std.mem.sort(Day, sorted, {}, before);
    for (sorted) |day| {
        var found = false;
        for (draft.purchase) |leg| {
            if (leg.number() != day.installment) continue;
            found = true;
            try draft.add(leg.reversedOn(draft.source.next(), day.day));
        }
        if (!found) return Refusal.notFound("transaction.installment.not_found").with("number", .{ .plain = day.installment });
    }
    return null;
}

fn before(_: void, a: Day, b: Day) bool {
    return a.installment < b.installment;
}

fn refundsOf(draft: *Draft, amount: money.Money, refunds: []const Refund) Allocator.Error!?Refusal {
    // What the installments reversed give back counts too: together, no more than was paid.
    var total: i128 = reversedOf(draft);
    for (refunds) |refund| {
        if (!refund.amount.isPositive()) return Refusal.rule("transaction.split.not_positive");
        total += refund.amount.cents;
    }
    if (total > amount.cents) return Refusal.rule("transaction.refund.over");
    for (refunds) |refund| {
        const item = itemOf(draft.purchase, refund.item, .incoming) orelse {
            return Refusal.rule("transaction.refund.item").with("item", .{ .text = refund.item });
        };
        const paid = itemOf(draft.purchase, refund.item, .outgoing) orelse firstPaid(draft.purchase, item);
        try draft.add(item.refundOf(draft.source.next(), refund.amount, refund.day));
        try draft.add(paid.refundOf(draft.source.next(), refund.amount, refund.day));
    }
    return null;
}

/// What the installments reversed of the draft give back: what leaves the accounts the purchase went into.
fn reversedOf(draft: *const Draft) i128 {
    var total: i128 = 0;
    for (draft.legs.items) |leg| {
        if (leg.kind == .reversal and leg.direction == .outgoing) total += leg.amount.cents;
    }
    return total;
}

fn itemOf(legs: []const Leg, memo: []const u8, direction: model.Direction) ?Leg {
    for (legs) |leg| {
        if (leg.direction == direction and std.mem.eql(u8, leg.memo orelse continue, memo)) return leg;
    }
    return null;
}

/// The first leg that pays; a purchase always has one.
fn firstPaid(legs: []const Leg, fallback: Leg) Leg {
    for (legs) |leg| {
        if (leg.direction == .outgoing) return leg;
    }
    return fallback;
}
