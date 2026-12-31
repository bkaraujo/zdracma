//! Whether two writings of a transaction move the same.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const model = @import("domain/ledger/transaction/types.zig");
const Leg = model.Leg;
const Transaction = model.Transaction;
const ledgers = @import("domain/ledger/types.zig");
const Ledger = ledgers.Ledger;
const ids = @import("domain/shared.zig").id;
const money = @import("domain/shared.zig").money;

/// Whether writing `updated` over `stored`, or as new, leaves what the month closed moves as it is.
pub fn sameClosed(ledger: *const Ledger, scratch: Allocator, stored: ?Transaction, updated: Transaction) Allocator.Error!bool {
    const days = @import("domain/ledger/closing/open.zig");
    const new = try days.closedLegs(ledger, scratch, updated);
    const before = stored orelse return new.len == 0;
    const old = try days.closedLegs(ledger, scratch, before);
    if (old.len == 0 and new.len == 0) return true;
    if (!date.eql(before.date, updated.date)) return false;
    return sameMoves(before, old, new) and sameMoves(before, new, old);
}

pub fn sameMovement(a: Leg, b: Leg) bool {
    if (a.kind != b.kind or a.direction != b.direction or !a.amount.eql(b.amount)) return false;
    if (!ids.eql(a.account, b.account) or !std.meta.eql(a.due, b.due)) return false;
    if (a.kind == .reversal) return a.installment == b.installment;
    return std.mem.eql(u8, a.memo orelse "", b.memo orelse "");
}

pub fn onlyReverses(ledger: *const Ledger, stored: Transaction, sent: Transaction) bool {
    if (!sameTexts(stored, sent) or stored.installments != sent.installments) return false;
    if (!std.mem.eql(u8, orEmpty(stored.name), orEmpty(sent.name))) return false;
    if (keptCount(ledger, stored) != keptCount(ledger, sent)) return false;
    return keeps(ledger, stored, sent) and keeps(ledger, sent, stored);
}

/// How many legs a reversal may not touch: one sent twice is not the same purchase.
fn keptCount(ledger: *const Ledger, transaction: Transaction) usize {
    var result: usize = 0;
    for (transaction.legs) |leg| result += @intFromBool(isKept(ledger, transaction, leg));
    return result;
}

fn isKept(ledger: *const Ledger, transaction: Transaction, leg: Leg) bool {
    return leg.kind == .purchase or ledger.isClosed(transaction.effective(leg));
}

/// Whether the legs of the purchase of `of`, and its reversals and refunds of the month closed, are in `by` as they are.
fn keeps(ledger: *const Ledger, of: Transaction, by: Transaction) bool {
    for (of.legs) |leg| {
        if (!isKept(ledger, of, leg)) continue;
        for (by.legs) |other| {
            if (sameLeg(of, leg, by, other)) break;
        } else return false;
    }
    return true;
}

fn sameLeg(of: Transaction, leg: Leg, by: Transaction, other: Leg) bool {
    return std.mem.eql(u8, orEmpty(leg.memo), orEmpty(other.memo)) and std.meta.eql(settled(of, leg), settled(by, other));
}

/// The leg with the day and the mark it counts with, its memo aside; the item of a reversal is that of what it undoes.
fn settled(transaction: Transaction, leg: Leg) Leg {
    var result = leg;
    result.due = transaction.effective(leg);
    result.realized = leg.realized orelse transaction.realized;
    result.memo = null;
    if (leg.kind != .purchase) result.item = null;
    return result;
}

/// Date, texts and mark of realized of the whole.
pub fn sameHeader(stored: Transaction, updated: Transaction) bool {
    return sameTexts(stored, updated) and stored.realized == updated.realized;
}

fn sameTexts(stored: Transaction, updated: Transaction) bool {
    if (!date.eql(stored.date, updated.date)) return false;
    if (!std.mem.eql(u8, shown(stored), shown(updated))) return false;
    return std.mem.eql(u8, orEmpty(stored.note), orEmpty(updated.note));
}

fn shown(transaction: Transaction) []const u8 {
    return orEmpty(transaction.description orelse transaction.name);
}

fn orEmpty(text: ?[]const u8) []const u8 {
    return text orelse "";
}

/// Whether each installment, direction, account and day of `of` moves the same in `by`.
pub fn sameMoves(stored: Transaction, of: []const Leg, by: []const Leg) bool {
    for (of) |leg| {
        if (!moved(stored, of, leg).eql(moved(stored, by, leg))) return false;
    }
    return true;
}

fn moved(stored: Transaction, legs: []const Leg, slot: Leg) money.Money {
    var total: money.Money = .zero;
    for (legs) |leg| {
        if (leg.installment != slot.installment or leg.direction != slot.direction or !ids.eql(leg.account, slot.account)) continue;
        if (std.meta.eql(stored.effective(leg), stored.effective(slot))) total = total.plus(leg.amount);
    }
    return total;
}

/// No mark sent changes whether an installment is realized. Both sides move the same installments.
pub fn sameMarks(stored: Transaction, before: []const Leg, after: []const Leg) bool {
    for (after) |leg| {
        if (leg.realized == null) continue;
        if (allRealized(after, leg.installment, true) != allRealized(before, leg.installment, stored.realized)) return false;
    }
    return true;
}

/// Whether every leg of the installment is realized, taking `fallback` for one without mark.
fn allRealized(legs: []const Leg, installment: ?u16, fallback: bool) bool {
    var result = true;
    for (legs) |leg| {
        if (leg.installment == installment) result = result and (leg.realized orelse fallback);
    }
    return result;
}
