//! What is settled when a transaction is written: the mark of realized and the due day of each leg
//! (`TransactionJDBCRepository` of the Java).
const std = @import("std");
const Allocator = std.mem.Allocator;

const model = @import("domain/ledger/transaction/types.zig");
const Leg = model.Leg;
const Transaction = model.Transaction;
const ids = @import("domain/shared.zig").id;

/// `updated` as it is written over `stored`: a leg without mark keeps that of the one it replaces, unless the mark of
/// the whole changed, which then prevails. A leg without item is on none, but the one sent as it is stored, with its
/// id, stays on its item; reversals and refunds follow the leg they undo.
pub fn resolve(scratch: Allocator, stored: ?Transaction, updated: Transaction) Allocator.Error!Transaction {
    const before: []const Leg = if (stored) |old| old.legs else &.{};
    const keep = if (stored) |old| old.realized == updated.realized else true;
    const replaced = try replacements(scratch, before, updated);
    var result = updated;
    const legs = try scratch.dupe(Leg, updated.legs);
    result.realized = true;
    for (legs, replaced) |*leg, found| {
        settle(leg, updated, if (keep) leg.realized orelse inherited(before, found) else null);
        leg.item = leg.item orelse itemOf(before, found, leg.id);
        result.realized = result.realized and leg.realized != false;
    }
    follow(legs);
    result.legs = legs;
    return result;
}

/// The mark and the due day `leg` is written with.
fn settle(leg: *Leg, updated: Transaction, mark: ?bool) void {
    leg.realized = mark orelse updated.realized;
    leg.due = if (leg.installment == null and leg.kind == .purchase) null else updated.effective(leg.*);
}

fn inherited(before: []const Leg, found: ?usize) ?bool {
    return before[found orelse return null].realized;
}

/// The item of the stored leg, when it is the very same.
fn itemOf(before: []const Leg, found: ?usize, id: ids.Id) ?ids.Id {
    const old = before[found orelse return null];
    return if (ids.eql(old.id, id)) old.item else null;
}

/// For each leg of `updated`, the stored one it replaces: claimed by id, then by position.
fn replacements(scratch: Allocator, before: []const Leg, updated: Transaction) Allocator.Error![]const ?usize {
    const taken = try scratch.alloc(bool, before.len);
    @memset(taken, false);
    const result = try scratch.alloc(?usize, updated.legs.len);
    for (result, updated.legs) |*slot, leg| slot.* = claim(before, taken, leg);
    for (result, updated.legs, 0..) |*slot, leg, position| {
        if (slot.* == null) slot.* = claimAt(before, taken, position, .{ .account = leg.account, .installed = updated.installed() });
    }
    return result;
}

fn claim(before: []const Leg, taken: []bool, leg: Leg) ?usize {
    for (before, 0..) |old, i| {
        if (!taken[i] and ids.eql(old.id, leg.id)) {
            taken[i] = true;
            return i;
        }
    }
    return null;
}

/// The account of the leg that looks for the one it replaces, and whether its transaction is in installments.
const Wanted = struct { account: ids.Id, installed: bool };

/// The stored leg of the same position: of the same account, or any in a purchase in installments.
fn claimAt(before: []const Leg, taken: []bool, position: usize, wanted: Wanted) ?usize {
    if (position >= before.len or taken[position]) return null;
    if (!wanted.installed and !ids.eql(before[position].account, wanted.account)) return null;
    taken[position] = true;
    return position;
}

/// Reversals and refunds are on the item of the leg of the purchase they undo; one whose leg is not there any more, as
/// when its memo changed, stays where it is.
pub fn follow(legs: []Leg) void {
    for (legs) |*leg| {
        if (leg.kind == .purchase) continue;
        const leg_undone = undone(legs, leg.*) orelse continue;
        leg.item = leg_undone.item;
    }
}

fn undone(legs: []const Leg, leg: Leg) ?Leg {
    for (legs) |other| {
        if (other.kind != .purchase or !ids.eql(other.account, leg.account) or !sameMemo(other.memo, leg.memo)) continue;
        if (leg.installment == null or leg.installment == other.installment) return other;
    }
    return null;
}

/// Whether both are of the same item of a purchase; no memo is the same as an empty one.
pub fn sameMemo(a: ?[]const u8, b: ?[]const u8) bool {
    return std.mem.eql(u8, a orelse "", b orelse "");
}
