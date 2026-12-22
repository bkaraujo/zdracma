//! Rules of the texts and legs of a transaction.
const std = @import("std");
const Allocator = std.mem.Allocator;

const texts = @import("commons/text.zig");
const charts = @import("domain/ledger/chart.zig");
const Chart = charts.Chart;
const model = @import("domain/ledger/transaction.zig");
const Leg = model.Leg;
const ids = @import("domain/shared/id.zig");
const money = @import("domain/shared/money.zig");
const refusal = @import("domain/shared/refusal.zig");
const Refusal = refusal.Refusal;

pub const description_max = 80;
pub const note_max = 500;
pub const memo_min = 2;
pub const memo_max = 80;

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
    if (longer(description, description_max)) return tooLong("transaction.description.too_long", description_max);
    if (longer(name, description_max)) return tooLong("transaction.name.too_long", description_max);
    if (longer(note, note_max)) return tooLong("transaction.annotation.too_long", note_max);
    return null;
}

fn longer(text: ?[]const u8, limit: usize) bool {
    return texts.length(text orelse return false) > limit;
}

fn tooLong(key: []const u8, limit: u32) Refusal {
    return Refusal.validation(key).with("max", .{ .plain = limit });
}

/// The rules of the legs of a transaction, in the order of the Java.
pub fn legsOf(chart: *const Chart, legs: []const Leg) ?Refusal {
    for (legs) |leg| {
        if (chart.find(leg.account) == null) return Refusal.notFound("account.not_found").with("id", .{ .id = leg.account });
    }
    if (values(legs)) |refused| return refused;
    if (memos(legs)) |refused| return refused;
    if (legs.len < 2) return Refusal.rule("transaction.splits.min");
    if (opposed(legs)) return Refusal.rule("transaction.account.repeated");
    return balance(chart, legs);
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
        if (length < memo_min) return Refusal.rule("transaction.split.memo_too_short").with("min", .{ .plain = memo_min }).at(i);
        if (length > memo_max) return Refusal.rule("transaction.split.memo_too_long").with("max", .{ .plain = memo_max }).at(i);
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
    for (legs) |leg| {
        const same = try numbered(scratch, legs, leg.number());
        if (balance(chart, same) != null or !oneDue(same)) return splits;
    }

    const installments = @import("domain/ledger/installments.zig");
    if (!installments.onCredit(chart, purchase)) return null;
    for (legs) |leg| {
        const same = try numbered(scratch, legs, leg.number());
        const first = try numbered(scratch, legs, legs[0].number());
        if (!covers(same, first) or !covers(first, same)) return Refusal.rule("transaction.installments.accounts");
    }
    return null;
}

pub fn numbered(scratch: Allocator, legs: []const Leg, number: u16) Allocator.Error![]const Leg {
    var result: std.ArrayList(Leg) = .empty;
    for (legs) |leg| {
        if (leg.number() == number) try result.append(scratch, leg);
    }
    return result.items;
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
