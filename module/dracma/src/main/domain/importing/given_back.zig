//! A credit written as the reversal or refund of a purchase, over what the purchase already has.
const std = @import("std");
const Allocator = std.mem.Allocator;

const documents = @import("domain/importing/document.zig");
const targets = @import("domain/importing/targets.zig");
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const model = @import("domain/ledger.zig").transaction;
const Transaction = model.Transaction;
const reversal = @import("domain/ledger.zig").transaction.reversal;
const ids = @import("domain/shared.zig").id;
const refusals = @import("domain/shared.zig").refusal;

const Outcome = refusals.Outcome(Transaction);

/// A line of the document and what it gives back.
pub const Credit = struct { target: targets.Target, line: documents.ParsedLine };

/// `current` is the purchase as it is now.
pub fn givenBack(ledger: *const Ledger, a: Allocator, current: Transaction, credit: Credit, source: ids.Source) Allocator.Error!Outcome {
    var days: std.ArrayList(reversal.Day) = .empty;
    var refunds: std.ArrayList(reversal.Refund) = .empty;
    for (current.legs) |leg| {
        if (leg.direction != .outgoing and leg.kind == .refund) continue;
        const day = current.effective(leg);
        switch (leg.kind) {
            .purchase => {},
            .reversal => try addDay(a, &days, .{ .installment = leg.number(), .day = day }),
            // The leg that leaves the item carries its memo; one without it is refused as the refund of no item.
            .refund => try refunds.append(a, .{ .item = leg.memo orelse "", .amount = leg.amount, .day = day }),
        }
    }
    const target = credit.target;
    if (target.item) |item| {
        try refunds.append(a, .{ .item = item, .amount = credit.line.amount, .day = credit.line.date });
    } else {
        if (current.reversed(target.installment)) return .{ .refused = .rule("import.reversal.gone") };
        try addDay(a, &days, .{ .installment = target.installment, .day = credit.line.date });
    }
    const spec: reversal.ReverseSpec = .{ .id = current.id, .days = days.items, .refunds = refunds.items, .source = source };
    return reversal.reversed(ledger, a, current, spec);
}

/// Once per installment.
fn addDay(a: Allocator, days: *std.ArrayList(reversal.Day), day: reversal.Day) Allocator.Error!void {
    for (days.items) |other| {
        if (other.installment == day.installment) return;
    }
    try days.append(a, day);
}
