//! Rules of the texts and legs of a transaction.
const std = @import("std");
const Allocator = std.mem.Allocator;

const texts = @import("commons/text.zig");
const charts = @import("domain/ledger/chart/types.zig");
const Chart = charts.Chart;
const model = @import("domain/ledger/transaction/types.zig");
const Leg = model.Leg;
const Limit = @import("domain/shared.zig").limit.Limit;
const ids = @import("domain/shared.zig").id;
const money = @import("domain/shared.zig").money;
const refusal = @import("domain/shared.zig").refusal;
const Refusal = refusal.Refusal;

/// The description of a transaction, in characters; its original name has the same limit.
pub const entry_description = Limit.of(.{ .id = "transaction.description", .max = 80 });
pub const description_max = entry_description.max;
/// The note of a transaction, in characters.
pub const entry_note = Limit.of(.{ .id = "transaction.note", .max = 500 });
pub const note_max = entry_note.max;
/// The memo of a leg that has one, in characters.
pub const leg_memo = Limit.of(.{ .id = "transaction.memo", .min = 2, .max = 80 });
pub const memo_min = leg_memo.min;
pub const memo_max = leg_memo.max;
/// More than any purchase needs: 999 installments split among accounts, each one reversed, and the refunds.
pub const leg_count = Limit.of(.{ .id = "transaction.legs", .min = 2, .max = 10_000 });
pub const legs_max = leg_count.max;

/// A typed text composed and without spaces at the ends.
pub fn clean(scratch: Allocator, typed: []const u8) Allocator.Error![]const u8 {
    return texts.compose(scratch, texts.strip(typed));
}

/// `clean`, null when not given or blank.
pub fn optional(scratch: Allocator, typed: ?[]const u8) Allocator.Error!?[]const u8 {
    const result = try clean(scratch, typed orelse return null);
    return if (result.len == 0) null else result;
}

/// The legs as the Java builds them: clean memo, and due only for installments and reversals.
pub fn built(scratch: Allocator, sent: []const Leg) Allocator.Error![]Leg {
    const result = try scratch.dupe(Leg, sent);
    for (result) |*leg| {
        leg.memo = try optional(scratch, leg.memo);
        if (leg.installment == null and leg.kind == .purchase) leg.due = null;
    }
    return result;
}

pub fn lengths(description: ?[]const u8, name: ?[]const u8, note: ?[]const u8) ?Refusal {
    if (entry_description.over(size(description))) return tooLong("transaction.description.too_long", entry_description);
    if (entry_description.over(size(name))) return tooLong("transaction.name.too_long", entry_description);
    if (entry_note.over(size(note))) return tooLong("transaction.annotation.too_long", entry_note);
    return null;
}

fn size(text: ?[]const u8) usize {
    return texts.length(text orelse return 0);
}

fn tooLong(key: []const u8, limit: Limit) Refusal {
    return Refusal.validation(key).with("max", .{ .plain = limit.max });
}

/// The rules of the legs of a transaction, in the order of the Java.
pub fn legsOf(chart: *const Chart, legs: []const Leg) ?Refusal {
    for (legs) |leg| {
        if (chart.find(leg.account) == null) return Refusal.notFound("account.not_found").with("id", .{ .id = leg.account });
    }
    if (values(legs)) |refused| return refused;
    if (memos(legs)) |refused| return refused;
    if (count(legs)) |refused| return refused;
    if (opposed(legs)) return Refusal.rule("transaction.account.repeated");
    return balance(chart, legs);
}

/// Two legs or more, and no more than `legs_max`.
pub fn count(legs: []const Leg) ?Refusal {
    if (leg_count.over(legs.len)) return Refusal.rule("transaction.splits.max").with("max", .{ .plain = legs_max });
    return if (leg_count.under(legs.len)) Refusal.rule("transaction.splits.min") else null;
}

pub fn value(amount: money.Money) ?Refusal {
    if (!amount.isPositive()) return Refusal.rule("transaction.split.not_positive");
    if (amount.order(money.max_leg) == .gt) return Refusal.rule("transaction.split.too_large").with("max", .{ .money = money.max_leg });
    return null;
}

fn values(legs: []const Leg) ?Refusal {
    for (legs) |leg| {
        if (!leg.amount.isPositive()) return value(leg.amount);
    }
    for (legs) |leg| {
        if (value(leg.amount)) |refused| return refused;
    }
    return null;
}

pub fn memos(legs: []const Leg) ?Refusal {
    for (legs, 0..) |leg, i| {
        const memo = leg.memo orelse continue;
        const length = texts.length(memo);
        if (leg_memo.under(length)) return Refusal.rule("transaction.split.memo_too_short").with("min", .{ .plain = memo_min }).at(i);
        if (leg_memo.over(length)) return Refusal.rule("transaction.split.memo_too_long").with("max", .{ .plain = memo_max }).at(i);
    }
    return null;
}

fn opposed(legs: []const Leg) bool {
    for (legs) |leg| {
        for (legs) |other| {
            if (ids.eql(leg.account, other.account) and leg.direction != other.direction) return true;
        }
    }
    return false;
}

/// Involves an asset or a liability, and what comes in goes out.
pub fn balance(chart: *const Chart, legs: []const Leg) ?Refusal {
    var held = false;
    var total: i128 = 0;

    const kind = @import("domain/ledger/kind.zig");
    for (legs) |leg| {
        total += if (leg.direction == .incoming) leg.amount.cents else -leg.amount.cents;
        held = held or kind.flags(chart.accounting(chart.get(leg.account))).balance_sheet;
    }
    if (!held) return Refusal.rule("transaction.balance.involve");
    return if (total == 0) null else Refusal.rule("transaction.balance.sum");
}

/// Each installment balances, has one due day and, on a card, the accounts of the others.
pub fn uneven(chart: *const Chart, scratch: Allocator, purchase: []const Leg, legs: []const Leg) Allocator.Error!?Refusal {
    const splits = Refusal.rule("transaction.installments.splits");
    const sorted = try byInstallment(scratch, legs);
    var each: Installments = .{ .sorted = sorted };
    while (each.next()) |same| {
        if (balance(chart, same) != null or !oneDue(same)) return splits;
    }

    const installments = @import("domain/ledger/installments.zig");
    if (!installments.onCredit(chart, purchase)) return null;
    var others: Installments = .{ .sorted = sorted };
    var known: ?[]const Leg = null;
    while (others.next()) |same| {
        const first = known orelse same;
        known = first;
        if (!covers(same, first) or !covers(first, same)) return Refusal.rule("transaction.installments.accounts");
    }
    return null;
}

/// The first refusal of `balance`, installment by installment.
pub fn balances(chart: *const Chart, scratch: Allocator, legs: []const Leg) Allocator.Error!?Refusal {
    var each: Installments = .{ .sorted = try byInstallment(scratch, legs) };
    while (each.next()) |same| {
        if (balance(chart, same)) |refused| return refused;
    }
    return null;
}

/// The legs of each installment, one after another, of legs in the order of `byInstallment`: one copy of the legs
/// serves them all.
const Installments = struct {
    sorted: []const Leg,

    fn next(self: *Installments) ?[]const Leg {
        if (self.sorted.len == 0) return null;
        var end: usize = 1;
        while (end < self.sorted.len and self.sorted[end].number() == self.sorted[0].number()) end += 1;
        defer self.sorted = self.sorted[end..];
        return self.sorted[0..end];
    }
};

fn byInstallment(scratch: Allocator, legs: []const Leg) Allocator.Error![]const Leg {
    const result = try scratch.dupe(Leg, legs);
    std.mem.sort(Leg, result, {}, earlier);
    return result;
}

fn earlier(_: void, a: Leg, b: Leg) bool {
    return a.number() < b.number();
}

fn oneDue(legs: []const Leg) bool {
    for (legs) |leg| {
        if (!std.meta.eql(leg.due, legs[0].due)) return false;
    }
    return true;
}

/// Whether every direction and account of `of` is in `by`.
fn covers(by: []const Leg, of: []const Leg) bool {
    for (of) |wanted| {
        for (by) |leg| {
            if (leg.direction == wanted.direction and ids.eql(leg.account, wanted.account)) break;
        } else return false;
    }
    return true;
}
