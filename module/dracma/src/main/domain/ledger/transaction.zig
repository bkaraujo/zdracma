//! A transaction and its legs, with what is derived from them.
const std = @import("std");

const date = @import("domain/shared.zig").date;
const Date = date.Date;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const Money = money.Money;

/// Whether the value comes into the account of the leg or goes out of it.
pub const Direction = enum {
    incoming,
    outgoing,

    pub fn opposite(self: Direction) Direction {
        return @enumFromInt(1 - @intFromEnum(self));
    }
};

/// `flg_reversal` 0, 1 and 2 of the Java.
pub const LegKind = enum { purchase, reversal, refund };

/// What a transaction does to one account.
pub const Leg = struct {
    id: Id,
    account: Id,
    direction: Direction,
    /// Positive.
    amount: Money,
    /// Null for what is paid at once, and for refunds.
    installment: ?u16 = null,
    /// The day it counts; null follows the date of the transaction and the installment (`Transaction.effective`).
    due: ?Date = null,
    /// Null in what is sent: the mark of the leg it replaces, or of the transaction. Written legs have it.
    realized: ?bool = null,
    kind: LegKind = .purchase,
    memo: ?[]const u8 = null,
    /// The item of a project the leg is on.
    item: ?Id = null,

    /// The installment, zero for what is paid at once.
    pub fn number(self: Leg) u16 {
        return self.installment orelse 0;
    }

    /// The leg that undoes this one whole on `day`.
    pub fn reversedOn(self: Leg, id: Id, day: Date) Leg {
        var result = self;
        result.id = id;
        result.direction = self.direction.opposite();
        result.due = day;
        result.kind = .reversal;
        return result;
    }

    /// The leg that gives back `part` of this one on `day`, without installment.
    pub fn refundOf(self: Leg, id: Id, part: Money, day: Date) Leg {
        var result = self.reversedOn(id, day);
        result.amount = part;
        result.installment = null;
        result.kind = .refund;
        return result;
    }
};

/// How much was undone: nothing, a part, or every installment reversed.
pub const Status = enum { none, partial, whole };

/// A purchase or any other move of value between accounts, with the legs that undo it.
pub const Transaction = struct {
    id: Id,
    /// Order of the first writing.
    written: u64 = 0,
    name: ?[]const u8 = null,
    description: ?[]const u8 = null,
    note: ?[]const u8 = null,
    date: Date,
    installments: u16 = 1,
    realized: bool = true,
    legs: []const Leg,

    /// The text that stands for it: the description, or the original name.
    pub fn shown(self: Transaction) []const u8 {
        return self.description orelse self.name orelse "";
    }

    pub fn installed(self: Transaction) bool {
        return self.installments > 1;
    }

    /// The day the leg counts in balances, periods, reports and closing.
    pub fn effective(self: Transaction, leg: Leg) Date {
        if (leg.due) |due| return due;
        const installment = leg.installment orelse return self.date;
        return date.addMonths(self.date, @as(i32, installment) - 1);
    }

    /// What the legs of the purchase move; reversals don't make it smaller.
    pub fn amount(self: Transaction) Money {
        var total: Money = .zero;
        for (self.legs) |leg| {
            if (leg.kind == .purchase and leg.direction == .incoming) total = total.plus(leg.amount);
        }
        return total;
    }

    /// What the reversals and refunds give back: what leaves the accounts the purchase went into.
    pub fn givenBack(self: Transaction) i128 {
        var total: i128 = 0;
        for (self.legs) |leg| {
            if (leg.kind != .purchase and leg.direction == .outgoing) total += leg.amount.cents;
        }
        return total;
    }

    /// Whether more is given back than was paid.
    pub fn overBack(self: Transaction) bool {
        return self.givenBack() > self.amount().cents;
    }

    /// Whether a refund doesn't say the item it gives back, the memo of the leg that leaves the item's account.
    pub fn namelessRefund(self: Transaction) bool {
        for (self.legs) |leg| {
            if (leg.kind == .refund and leg.direction == .outgoing and leg.memo == null) return true;
        }
        return false;
    }

    /// Whether the installment (zero for what is paid at once) is reversed whole.
    pub fn reversed(self: Transaction, number: u16) bool {
        for (self.legs) |leg| {
            if (leg.kind == .reversal and leg.number() == number) return true;
        }
        return false;
    }

    pub fn status(self: Transaction) Status {
        var installments = false;
        var refunds = false;
        var whole = true;
        for (self.legs) |leg| {
            switch (leg.kind) {
                .purchase => whole = whole and self.reversed(leg.number()),
                .reversal => installments = true,
                .refund => refunds = true,
            }
        }
        if (!installments) return if (refunds) .partial else .none;
        return if (whole) .whole else .partial;
    }

    /// The legs of one kind.
    pub fn only(self: Transaction, scratch: std.mem.Allocator, kind: LegKind) std.mem.Allocator.Error![]Leg {
        var result: std.ArrayList(Leg) = .empty;
        for (self.legs) |leg| {
            if (leg.kind == kind) try result.append(scratch, leg);
        }
        return result.items;
    }
};
