//! Editing a transaction and sending one installment again. These only decide, as `creation.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const closing = @import("domain/ledger/closing.zig");
const check = @import("domain/ledger/transaction/check.zig");
const creation = @import("domain/ledger/transaction/creation.zig");
const marks = @import("domain/ledger/transaction/marks.zig");
const revision = @import("domain/ledger/transaction/revision.zig");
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

/// A stored transaction as it is to be; its reversals and refunds stay as stored.
pub const UpdateSpec = struct {
    id: ids.Id,
    description: ?[]const u8,
    note: ?[]const u8 = null,
    realized: bool = true,
    /// The day of the purchase; null keeps the stored one.
    date: ?@TypeOf(@as(Transaction, undefined).date) = null,
    /// Reversals among them are ignored.
    legs: []const Leg,
    source: ids.Source,
};

/// The new value of one installment of a stored purchase.
pub const InstallmentSpec = struct { id: ids.Id, installment: u16, amount: money.Money };

pub fn update(ledger: *const Ledger, scratch: Allocator, spec: UpdateSpec) Allocator.Error!Outcome {
    const sent: Transaction = .{ .id = spec.id, .date = .{ .year = 1, .month = 1, .day = 1 }, .legs = try check.built(scratch, spec.legs) };
    const legs = try sent.only(scratch, .purchase);
    const stored = ledger.transactions.find(spec.id);
    const description = try check.optional(scratch, spec.description);
    const note = try check.optional(scratch, spec.note);
    if (textRefusal(stored, description, note)) |refused| return .{ .refused = refused };
    if (check.legsOf(&ledger.chart, legs)) |refused| return .{ .refused = refused };
    const found = (stored orelse return .{ .refused = creation.missing(spec.id) }).*;
    if (ledger.projects.touchesArchived(found)) return .{ .refused = Refusal.rule("project.archived") };
    var updated = found;
    updated.description = description;
    updated.note = note;
    updated.realized = spec.realized;
    updated.date = spec.date orelse found.date;
    switch (try rewritten(ledger, scratch, found, .{ .purchase = found, .legs = legs, .source = spec.source })) {
        .refused => |refused| return .{ .refused = refused },
        .done => |result| updated.legs = result,
    }
    updated.installments = total(found, updated.legs);
    if (updated.overBack() and !found.overBack()) return .{ .refused = Refusal.rule("transaction.refund.over") };
    if (closing.daysRefusal(updated)) |refused| return .{ .refused = refused };
    if (try closing.allowUpdate(ledger, scratch, found, updated)) |refused| return .{ .refused = refused };
    if (ledger.projects.touchesArchived(updated)) return .{ .refused = Refusal.rule("project.archived") };
    return .{ .done = try marks.resolve(scratch, found, updated) };
}

pub fn updateInstallment(ledger: *const Ledger, scratch: Allocator, spec: InstallmentSpec) Allocator.Error!Outcome {
    if (check.value(spec.amount)) |refused| return .{ .refused = refused };
    const stored = (ledger.transactions.find(spec.id) orelse return .{ .refused = creation.missing(spec.id) }).*;
    const legs = try scratch.dupe(Leg, stored.legs);
    var found: usize = 0;
    for (legs) |*leg| {
        if (leg.kind != .purchase or leg.installment != spec.installment) continue;
        leg.amount = spec.amount;
        found += 1;
        if (closing.openDay(ledger, stored.effective(leg.*))) |refused| return .{ .refused = refused };
    }
    if (found == 0) return .{ .refused = Refusal.notFound("transaction.installment.not_found").with("number", .{ .plain = spec.installment }) };
    // One value says nothing of how an installment split among accounts shares it.
    if (found > 2) return .{ .refused = Refusal.rule("transaction.installments.splits") };
    if (ledger.projects.touchesArchived(stored)) return .{ .refused = Refusal.rule("project.archived") };
    if (stored.reversed(spec.installment)) return .{ .refused = Refusal.rule("transaction.reversal.changed") };
    var updated = stored;
    updated.legs = legs;
    return .{ .done = try marks.resolve(scratch, stored, updated) };
}

fn textRefusal(stored: ?*const Transaction, description: ?[]const u8, note: ?[]const u8) ?Refusal {
    if (description == null) {
        if (stored) |transaction| {
            if (transaction.name == null) return Refusal.rule("transaction.name_or_description");
        }
    }
    return check.lengths(description, null, note);
}

/// The new legs, with the reversals and refunds, which stay as stored.
fn rewritten(ledger: *const Ledger, scratch: Allocator, stored: Transaction, sent: revision.Sent) Allocator.Error!refusal.Outcome([]const Leg) {
    var purchase = stored;
    purchase.legs = try stored.only(scratch, .purchase);
    var legs = sent.legs;
    if (stored.installed()) {
        switch (try revision.revised(&ledger.chart, scratch, .{ .purchase = purchase, .legs = legs, .source = sent.source })) {
            .refused => |refused| return .{ .refused = refused },
            .done => |result| legs = result,
        }
    } else if (!numberedAs(stored, legs)) return .{ .refused = Refusal.rule("transaction.installments.splits") };
    legs = try revision.billed(scratch, purchase, legs);
    if (!mirrors(stored, legs)) return .{ .refused = Refusal.rule("transaction.reversal.changed") };
    var result: std.ArrayList(Leg) = .empty;
    try result.appendSlice(scratch, legs);
    for (stored.legs) |leg| {
        if (leg.kind != .purchase) try result.append(scratch, leg);
    }
    return .{ .done = result.items };
}

/// Whether what is paid at once has no installment it did not have.
fn numberedAs(stored: Transaction, legs: []const Leg) bool {
    for (legs) |leg| {
        if (leg.installment == null) continue;
        for (stored.legs) |old| {
            if (old.installment == leg.installment) break;
        } else return false;
    }
    return true;
}

/// Whether each reversed installment of `legs` moves what its reversals undo.
fn mirrors(stored: Transaction, legs: []const Leg) bool {
    for (stored.legs) |reversal| {
        if (reversal.kind == .reversal and !undoes(stored, legs, reversal)) return false;
    }
    for (legs) |leg| {
        if (stored.reversed(leg.number()) and !undone(stored, legs, leg)) return false;
    }
    return true;
}

fn undoes(stored: Transaction, legs: []const Leg, reversal: Leg) bool {
    const slot: Slot = .{ .number = reversal.number(), .direction = reversal.direction.opposite(), .account = reversal.account };
    const undoing: Slot = .{ .number = slot.number, .direction = reversal.direction, .account = slot.account };
    return sum(legs, slot, .purchase).eql(sum(stored.legs, undoing, .reversal));
}

fn undone(stored: Transaction, legs: []const Leg, leg: Leg) bool {
    const mirror: Slot = .{ .number = leg.number(), .direction = leg.direction.opposite(), .account = leg.account };
    return sum(legs, .{ .number = leg.number(), .direction = leg.direction, .account = leg.account }, .purchase)
        .eql(sum(stored.legs, mirror, .reversal));
}

/// One side of an installment on an account: what a reversal is compared by with what it undoes.
const Slot = struct { number: u16, direction: model.Direction, account: ids.Id };

/// What the legs of `kind` of a slot move; the sent ones are all purchase.
fn sum(legs: []const Leg, slot: Slot, kind: model.LegKind) money.Money {
    var result: money.Money = .zero;
    for (legs) |leg| {
        if (leg.kind != kind or leg.number() != slot.number) continue;
        if (leg.direction == slot.direction and ids.eql(leg.account, slot.account)) result = result.plus(leg.amount);
    }
    return result;
}

fn total(stored: Transaction, legs: []const Leg) u16 {
    var result = stored.installments;
    if (!stored.installed()) return result;
    for (legs) |leg| result = @max(result, leg.number());
    return result;
}
