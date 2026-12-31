//! What the closed month and the frozen accounts refuse of a write. `stored` is what is written; `updated` is what would
//! be, with the marks of the legs still as sent.
const std = @import("std");
const Allocator = std.mem.Allocator;

const days = @import("domain/ledger/closing/open.zig");
const sames = @import("domain/ledger/closing/same.zig");
const model = @import("domain/ledger/transaction/types.zig");
const Leg = model.Leg;
const Transaction = model.Transaction;
const ledgers = @import("domain/ledger/types.zig");
const Ledger = ledgers.Ledger;
const ids = @import("domain/shared.zig").id;
const money = @import("domain/shared.zig").money;
const refusal = @import("domain/shared.zig").refusal;
const Refusal = refusal.Refusal;

pub fn allowCreate(ledger: *const Ledger, created: Transaction) ?Refusal {
    return days.open(ledger, created) orelse brought(ledger, created.legs, &.{});
}

pub fn allowUpdate(ledger: *const Ledger, scratch: Allocator, stored: Transaction, updated: Transaction) Allocator.Error!?Refusal {
    if (brought(ledger, updated.legs, stored.legs)) |refused| return refused;
    const before = try days.closedLegs(ledger, scratch, stored);
    const after = try days.closedLegs(ledger, scratch, updated);
    if (before.len == 0 and after.len == 0) return null;
    if (!stored.installed() or !sames.sameHeader(stored, updated)) return days.closedRefusal(ledger);
    const same = sames.sameMoves(stored, before, after) and sames.sameMoves(stored, after, before) and sames.sameMarks(stored, before, after);
    return if (same) null else days.closedRefusal(ledger);
}

/// What comes from outside says only how the transaction would be: a change of nothing but reversals and refunds after
/// the month closed is one of `allowReverse`, which the month of the purchase does not refuse; any other is an update.
pub fn allowSent(ledger: *const Ledger, scratch: Allocator, stored: Transaction, sent: Transaction) Allocator.Error!?Refusal {
    if (!sames.onlyReverses(ledger, stored, sent)) return allowUpdate(ledger, scratch, stored, sent);
    return brought(ledger, sent.legs, stored.legs);
}

/// A reversal keeps the date of the purchase: each leg counts on the same day in both.
pub fn allowReverse(ledger: *const Ledger, stored: Transaction, reversed: Transaction) ?Refusal {
    return changed(ledger, stored, stored.legs, reversed.legs) orelse changed(ledger, stored, reversed.legs, stored.legs);
}

/// A reversal or refund of `of` that `by` doesn't have and counts up to the end of the month closed.
fn changed(ledger: *const Ledger, stored: Transaction, of: []const Leg, by: []const Leg) ?Refusal {
    for (of) |leg| {
        if (leg.kind == .purchase or countOf(of, leg) == countOf(by, leg)) continue;
        if (ledger.isClosed(stored.effective(leg))) return days.closedRefusal(ledger);
    }
    return null;
}

fn countOf(legs: []const Leg, wanted: Leg) usize {
    var found: usize = 0;
    for (legs) |leg| found += @intFromBool(sames.sameMovement(leg, wanted));
    return found;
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

/// What the closed legs move on each item stays as it is.
pub fn itemsRefusal(ledger: *const Ledger, scratch: Allocator, stored: Transaction, linked: Transaction) Allocator.Error!?Refusal {
    const before = try days.closedLegs(ledger, scratch, stored);
    const after = try days.closedLegs(ledger, scratch, linked);
    const same = sameItems(before, after) and sameItems(after, before);
    return if (same) null else days.closedRefusal(ledger);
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
