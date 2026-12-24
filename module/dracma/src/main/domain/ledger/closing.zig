//! What the closed month and the frozen accounts refuse (`LedgerTransactionRules` of the Java). `stored` is what is
//! written; `updated` is what would be, with the marks of the legs still as sent.
const std = @import("std");
const Allocator = std.mem.Allocator;

const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const model = @import("domain/ledger/transaction.zig");
const Leg = model.Leg;
const Transaction = model.Transaction;
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const money = @import("domain/shared/money.zig");
const refusal = @import("domain/shared/refusal.zig");
const Refusal = refusal.Refusal;

/// A ledger closes up to a month of the calendar, of the years 1 to 9999; none opens it all.
pub fn periodRefusal(period: ?date.YearMonth) ?Refusal {
    const month = period orelse return null;
    return if (date.valid(date.first(month))) null else Refusal.validation("ledger.period.range");
}

/// The day of the transaction, and that of each leg, are of the years 1 to 9999: one past them could not be read again.
pub fn daysRefusal(transaction: Transaction) ?Refusal {
    const refused = Refusal.validation("transaction.date.range");
    if (!date.valid(transaction.date)) return refused;
    for (transaction.legs) |leg| {
        if (!date.valid(transaction.effective(leg))) return refused;
    }
    return null;
}

/// Refused up to the end of the month closed.
pub fn openDay(ledger: *const Ledger, day: date.Date) ?Refusal {
    return if (ledger.isClosed(day)) closedRefusal(ledger) else null;
}

/// Refused when a leg counts up to the end of the month closed.
pub fn open(ledger: *const Ledger, transaction: Transaction) ?Refusal {
    for (transaction.legs) |leg| {
        if (ledger.isClosed(transaction.effective(leg))) return closedRefusal(ledger);
    }
    return null;
}

pub fn allowCreate(ledger: *const Ledger, created: Transaction) ?Refusal {
    return open(ledger, created) orelse brought(ledger, created.legs, &.{});
}

pub fn allowUpdate(ledger: *const Ledger, scratch: Allocator, stored: Transaction, updated: Transaction) Allocator.Error!?Refusal {
    if (brought(ledger, updated.legs, stored.legs)) |refused| return refused;
    const before = try closedLegs(ledger, scratch, stored);
    const after = try closedLegs(ledger, scratch, updated);
    if (before.len == 0 and after.len == 0) return null;
    if (!stored.installed() or !sameHeader(stored, updated)) return closedRefusal(ledger);
    const same = sameMoves(stored, before, after) and sameMoves(stored, after, before) and sameMarks(stored, before, after);
    return if (same) null else closedRefusal(ledger);
}

/// What comes from outside says only how the transaction would be: a change of nothing but reversals and refunds after
/// the month closed is one of `allowReverse`, which the month of the purchase does not refuse; any other is an update.
pub fn allowSent(ledger: *const Ledger, scratch: Allocator, stored: Transaction, sent: Transaction) Allocator.Error!?Refusal {
    if (!onlyReverses(ledger, stored, sent)) return allowUpdate(ledger, scratch, stored, sent);
    return brought(ledger, sent.legs, stored.legs);
}

fn onlyReverses(ledger: *const Ledger, stored: Transaction, sent: Transaction) bool {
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

/// Whether writing `updated` over `stored`, or as new, leaves what the month closed moves as it is.
pub fn sameClosed(ledger: *const Ledger, scratch: Allocator, stored: ?Transaction, updated: Transaction) Allocator.Error!bool {
    const new = try closedLegs(ledger, scratch, updated);
    const before = stored orelse return new.len == 0;
    const old = try closedLegs(ledger, scratch, before);
    if (old.len == 0 and new.len == 0) return true;
    if (date.order(before.date, updated.date) != .eq) return false;
    return sameMoves(before, old, new) and sameMoves(before, new, old);
}

/// What the closed legs move on each item stays as it is.
pub fn itemsRefusal(ledger: *const Ledger, scratch: Allocator, stored: Transaction, linked: Transaction) Allocator.Error!?Refusal {
    const before = try closedLegs(ledger, scratch, stored);
    const after = try closedLegs(ledger, scratch, linked);
    const same = sameItems(before, after) and sameItems(after, before);
    return if (same) null else closedRefusal(ledger);
}

/// Whether each installment, direction, account and item of `of` moves the same in `by`.
fn sameItems(of: []const Leg, by: []const Leg) bool {
    for (of) |leg| {
        if (!onItem(of, leg).eql(onItem(by, leg))) return false;
    }
    return true;
}

fn onItem(legs: []const Leg, slot: Leg) money.Money {
    var total: money.Money = .zero;
    for (legs) |leg| {
        if (leg.installment != slot.installment or leg.direction != slot.direction or !ids.eql(leg.account, slot.account)) continue;
        if (std.meta.eql(leg.item, slot.item)) total = total.plus(leg.amount);
    }
    return total;
}

/// A reversal keeps the date of the purchase: each leg counts on the same day in both.
pub fn allowReverse(ledger: *const Ledger, stored: Transaction, reversed: Transaction) ?Refusal {
    return changed(ledger, stored, stored.legs, reversed.legs) orelse changed(ledger, stored, reversed.legs, stored.legs);
}

/// A reversal or refund of `of` that `by` doesn't have and counts up to the end of the month closed.
fn changed(ledger: *const Ledger, stored: Transaction, of: []const Leg, by: []const Leg) ?Refusal {
    for (of) |leg| {
        if (leg.kind == .purchase or countOf(of, leg) == countOf(by, leg)) continue;
        if (ledger.isClosed(stored.effective(leg))) return closedRefusal(ledger);
    }
    return null;
}

fn countOf(legs: []const Leg, wanted: Leg) usize {
    var found: usize = 0;
    for (legs) |leg| found += @intFromBool(sameMovement(leg, wanted));
    return found;
}

pub fn sameMovement(a: Leg, b: Leg) bool {
    if (a.kind != b.kind or a.direction != b.direction or !a.amount.eql(b.amount)) return false;
    if (!ids.eql(a.account, b.account) or !std.meta.eql(a.due, b.due)) return false;
    if (a.kind == .reversal) return a.installment == b.installment;
    return std.mem.eql(u8, a.memo orelse "", b.memo orelse "");
}

/// The first account in order of name that `legs` bring in, one `stored` doesn't move, and is frozen.
fn brought(ledger: *const Ledger, legs: []const Leg, stored: []const Leg) ?Refusal {
    var found: ?[]const u8 = null;
    for (legs) |leg| {
        if (moves(stored, leg.account) or !ledger.chart.frozen(leg.account)) continue;
        const name = ledger.chart.get(leg.account).name;
        if (found) |current| {
            if (!std.mem.lessThan(u8, name, current)) continue;
        }
        found = name;
    }
    const name = found orelse return null;
    return Refusal.rule("transaction.account.inactive").with("name", .{ .text = name });
}

fn moves(legs: []const Leg, account: ids.Id) bool {
    for (legs) |leg| {
        if (ids.eql(leg.account, account)) return true;
    }
    return false;
}

/// Only for a ledger with a month closed.
// unwraps: 1
fn closedRefusal(ledger: *const Ledger) Refusal {
    const month = ledger.closed.?;
    return Refusal.rule("ledger.closed").with("year", .{ .plain = month.year }).with("month", .{ .code = month.month });
}

/// The legs that count up to the end of the month closed, on the days `transaction` itself gives them.
fn closedLegs(ledger: *const Ledger, scratch: Allocator, transaction: Transaction) Allocator.Error![]const Leg {
    var result: std.ArrayList(Leg) = .empty;
    for (transaction.legs) |leg| {
        if (ledger.isClosed(transaction.effective(leg))) try result.append(scratch, leg);
    }
    return result.items;
}

/// Date, texts and mark of realized of the whole.
fn sameHeader(stored: Transaction, updated: Transaction) bool {
    return sameTexts(stored, updated) and stored.realized == updated.realized;
}

fn sameTexts(stored: Transaction, updated: Transaction) bool {
    if (date.order(stored.date, updated.date) != .eq) return false;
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
fn sameMoves(stored: Transaction, of: []const Leg, by: []const Leg) bool {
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
fn sameMarks(stored: Transaction, before: []const Leg, after: []const Leg) bool {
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
