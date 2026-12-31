//! The new legs of an edited purchase, from what was sent. `purchase` is the stored one with only its purchase legs.
const std = @import("std");
const Allocator = std.mem.Allocator;

const charts = @import("domain/ledger/chart/types.zig");
const Chart = charts.Chart;
const installments = @import("domain/ledger/installments.zig");
const model = @import("domain/ledger/transaction/types.zig");
const Leg = model.Leg;
const Transaction = model.Transaction;
const ids = @import("domain/shared.zig").id;
const money = @import("domain/shared.zig").money;
const refusal = @import("domain/shared.zig").refusal;
const Refusal = refusal.Refusal;

const Outcome = refusal.Outcome([]const Leg);

/// The refusal of legs that do not fit the installments of the purchase.
const splits: Outcome = .{ .refused = .{ .kind = .rule, .key = "transaction.installments.splits" } };

/// The stored purchase and the legs sent to replace its own; `source` gives the ids of the ones made here.
pub const Sent = struct { purchase: Transaction, legs: []const Leg, source: ids.Source };

/// The legs of a purchase in installments: from the two legs of the purchase, or leg by leg.
pub fn revised(chart: *const Chart, scratch: Allocator, sent: Sent) Allocator.Error!Outcome {
    const kept = stored(sent.purchase) orelse return splits;

    const creation = @import("domain/ledger/transaction/creation.zig");
    if (creation.isPurchase(sent.legs)) return redistributed(scratch, sent, kept);
    for (sent.legs) |leg| {
        if (leg.installment == null) return splits;
    }
    if (!follows(chart, sent, kept)) return splits;

    const check = @import("domain/ledger/transaction/check.zig");
    if (try check.uneven(chart, scratch, sent.purchase.legs, sent.legs)) |refused| return .{ .refused = refused };
    return .{ .done = sent.legs };
}

/// The legs with the due day of the stored installment, when sent without one.
pub fn billed(scratch: Allocator, purchase: Transaction, legs: []const Leg) Allocator.Error![]const Leg {
    const result = try scratch.dupe(Leg, legs);
    for (result) |*leg| {
        if (leg.due == null) leg.due = dueOf(purchase, leg.installment);
    }
    return result;
}

fn dueOf(purchase: Transaction, installment: ?u16) ?@import("commons/time.zig").date.Date {
    for (purchase.legs) |leg| {
        if (leg.installment == installment and leg.installment != null) return leg.due;
    }
    return null;
}

/// The least and the greatest number among the installments, and how many there are.
const Range = struct { first: u16, last: u16, count: u16 };

/// The installments the purchase has; null without a numbered leg.
fn stored(purchase: Transaction) ?Range {
    var range: Range = .{ .first = std.math.maxInt(u16), .last = 0, .count = 0 };
    for (purchase.legs, 0..) |leg, i| {
        const number = leg.installment orelse continue;
        range.first = @min(range.first, number);
        range.last = @max(range.last, number);
        range.count += @intFromBool(!has(purchase.legs[0..i], number));
    }
    return if (range.count == 0) null else range;
}

fn has(legs: []const Leg, number: u16) bool {
    for (legs) |leg| {
        if (leg.installment == number) return true;
    }
    return false;
}

/// The same total keeps the amount of each installment; a new one shares again.
fn redistributed(scratch: Allocator, sent: Sent, kept: Range) Allocator.Error!Outcome {
    const out: usize = @intFromBool(sent.legs[0].direction != .outgoing);
    const amount = sent.legs[out].amount;
    if (amount.cents < kept.count) {
        return .{ .refused = Refusal.rule("transaction.installments.too_small").with("count", .{ .plain = kept.count }) };
    }
    const result = try installments.legs(scratch, .{
        .from = sent.legs[out].account,
        .to = sent.legs[1 - out].account,
        .amount = amount,
        .total = sent.purchase.installments,
        .first = kept.first,
        .source = sent.source,
    });
    for (result) |*leg| leg.item = keptItem(sent, leg.*);
    if (amount.eql(sent.purchase.amount())) {
        for (result) |*leg| leg.amount = keptAmount(sent.purchase, leg.installment);
    }
    return .{ .done = result };
}

/// The two legs stand for all the installments: the item is that of the leg sent on the same side, else what each
/// installment has.
fn keptItem(sent: Sent, leg: Leg) ?ids.Id {
    for (sent.legs) |each| {
        if (each.direction == leg.direction) if (each.item) |item| return item;
    }
    for (sent.purchase.legs) |old| {
        if (old.installment == leg.installment and old.direction == leg.direction and ids.eql(old.account, leg.account)) return old.item;
    }
    return null;
}

/// What the installment moves: of one split among accounts, all of them.
fn keptAmount(purchase: Transaction, installment: ?u16) money.Money {
    var result: money.Money = .zero;
    for (purchase.legs) |leg| {
        if (leg.installment == installment and leg.direction == .incoming) result = result.plus(leg.amount);
    }
    return result;
}

/// Sends every stored installment; new ones only after the last, in sequence, and never on a card.
fn follows(chart: *const Chart, sent: Sent, kept: Range) bool {
    for (sent.purchase.legs) |leg| {
        const number = leg.installment orelse continue;
        if (!has(sent.legs, number)) return false;
    }
    var next = kept.last + 1;
    while (has(sent.legs, next)) next += 1;
    if (!allKnown(sent, kept.last, next)) return false;
    if (next == kept.last + 1) return true;
    return !installments.installment_count.over(next - 1) and !installments.onCredit(chart, sent.purchase.legs);
}

/// Whether each new number is of the sequence that goes after `last` up to before `next`.
fn allKnown(sent: Sent, last: u16, next: u16) bool {
    for (sent.legs) |leg| {
        const number = leg.number();
        if (!has(sent.purchase.legs, number) and (number <= last or number >= next)) return false;
    }
    return true;
}
