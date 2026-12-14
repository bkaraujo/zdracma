//! A credit written as the reversal or refund of a purchase, over what the purchase already has.
const std = @import("std");
const ids = @import("id.zig");
const refusals = @import("refusal.zig");
const model = @import("accounting/transaction.zig");
const ledgers = @import("accounting/ledger.zig");
const reversal = @import("accounting/reversal.zig");
const targets = @import("importing/targets.zig");
const documents = @import("importing/document.zig");
const Allocator = std.mem.Allocator;
const Ledger = ledgers.Ledger;
const Transaction = model.Transaction;
const Outcome = refusals.Outcome(Transaction);

pub const Credit = struct { target: targets.Target, line: documents.ParsedLine };

/// `current` is the purchase as it is now.
// unwraps: 1
pub fn givenBack(ledger: *const Ledger, a: Allocator, current: Transaction, credit: Credit, source: ids.Source) Allocator.Error!Outcome {
    var days: std.ArrayList(reversal.Day) = .empty;
    var refunds: std.ArrayList(reversal.Refund) = .empty;
    for (current.legs) |leg| {
        if (leg.direction != .outgoing and leg.kind == .refund) continue;
        const day = current.effective(leg);
        switch (leg.kind) {
            .purchase => {},
            .reversal => try addDay(a, &days, .{ .installment = leg.number(), .day = day }),
            // The leg that leaves the item carries its memo.
            .refund => try refunds.append(a, .{ .item = leg.memo.?, .amount = leg.amount, .day = day }),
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
