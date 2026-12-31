//! An entry as its drawer shows it: lines, each a value that leaves one account and enters another in an installment,
//! that is, a pair of legs. Legs of one installment that are not pairs of the same value (a split) pair by parts: an
//! outgoing leg of 100 and two incoming of 60 and 40 are two lines. A line becomes its two legs again to be written.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const model = @import("domain/ledger/transaction/types.zig");
const Leg = model.Leg;
const Transaction = model.Transaction;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const Money = money.Money;

/// A value that leaves `from` and enters `to`: two legs seen as one.
pub const Line = struct {
    /// Null for what is paid at once.
    installment: ?u16 = null,
    /// The day it counts, as stored; null follows the transaction's.
    due: ?date.Date = null,
    from: Id,
    to: Id,
    /// Positive.
    amount: Money,
    memo: ?[]const u8 = null,
    item: ?Id = null,
    kind: model.LegKind = .purchase,
    realized: ?bool = null,
};

/// What the lines are of: the purchase, or what undoes it (reversals and refunds).
pub const Part = enum { purchase, undoing };

/// The lines of `part` of `transaction`, in the order of their first leg.
pub fn of(a: Allocator, transaction: Transaction, part: Part) Allocator.Error![]const Line {
    var result: std.ArrayList(Line) = .empty;
    var done: std.ArrayList(Slot) = .empty;
    for (transaction.legs) |leg| {
        if ((leg.kind == .purchase) != (part == .purchase)) continue;
        const slot: Slot = .{ .kind = leg.kind, .installment = leg.installment };
        if (contains(done.items, slot)) continue;
        try done.append(a, slot);
        try paired(a, &result, transaction.legs, slot);
    }
    return result.items;
}

/// The legs that write `lines`, two each, with new ids.
pub fn legsOf(a: Allocator, lines: []const Line, source: ids.Source) Allocator.Error![]const Leg {
    const result = try a.alloc(Leg, lines.len * 2);
    for (lines, 0..) |line, index| {
        const common: Leg = .{
            .id = source.next(),
            .account = line.from,
            .direction = .outgoing,
            .amount = line.amount,
            .installment = line.installment,
            .due = line.due,
            .realized = line.realized,
            .memo = line.memo,
            .item = line.item,
        };
        result[index * 2] = common;
        result[index * 2 + 1] = common;
        result[index * 2 + 1].id = source.next();
        result[index * 2 + 1].account = line.to;
        result[index * 2 + 1].direction = .incoming;
    }
    return result;
}

/// The day the line counts.
pub fn day(transaction: Transaction, line: Line) date.Date {
    const leg: Leg = .{ .id = @splat(0), .account = line.from, .direction = .outgoing, .amount = line.amount };
    var placed = leg;
    placed.installment = line.installment;
    placed.due = line.due;
    return transaction.effective(placed);
}

/// The legs that pair with one another: those of one kind in one installment.
const Slot = struct { kind: model.LegKind, installment: ?u16 };

fn contains(slots: []const Slot, slot: Slot) bool {
    for (slots) |each| {
        if (each.kind == slot.kind and each.installment == slot.installment) return true;
    }
    return false;
}

/// A leg and what of its value is not in a line yet.
const Rest = struct { leg: Leg, left: i64 };

/// The lines of one slot: each outgoing leg against the incoming ones, in order, by the parts they have in common.
fn paired(a: Allocator, result: *std.ArrayList(Line), legs: []const Leg, slot: Slot) Allocator.Error!void {
    var outs: std.ArrayList(Rest) = .empty;
    var ins: std.ArrayList(Rest) = .empty;
    for (legs) |leg| {
        if (leg.kind != slot.kind or leg.installment != slot.installment) continue;
        const side = if (leg.direction == .outgoing) &outs else &ins;
        try side.append(a, .{ .leg = leg, .left = leg.amount.cents });
    }
    var i: usize = 0;
    var j: usize = 0;
    while (i < outs.items.len and j < ins.items.len) {
        const out = &outs.items[i];
        const in = &ins.items[j];
        const part = @min(out.left, in.left);
        try result.append(a, lineOf(out.leg, in.leg, part));
        out.left -= part;
        in.left -= part;
        if (out.left == 0) i += 1;
        if (in.left == 0) j += 1;
    }
}

/// The memo, the item and the mark of the incoming leg (the category's), else of the outgoing. What undoes goes the other
/// way: there the category's memo, which names the item given back, is that of the outgoing leg.
fn lineOf(out: Leg, in: Leg, cents: i64) Line {
    return .{
        .installment = out.installment,
        .due = in.due orelse out.due,
        .from = out.account,
        .to = in.account,
        .amount = .of(cents),
        .memo = if (out.kind == .purchase) in.memo orelse out.memo else out.memo orelse in.memo,
        .item = in.item orelse out.item,
        .kind = out.kind,
        .realized = in.realized orelse out.realized,
    };
}
