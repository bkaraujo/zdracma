//! The methods of the types of `ledger/statement`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const periods = @import("domain/ledger/period.zig");
const types = @import("domain/ledger/statement/types.zig");
const Figures = types.Figures;
const Line = types.Line;
const Show = types.Show;
const Statement = types.Statement;
const ledgers = @import("domain/ledger/types.zig");
const Ledger = ledgers.Ledger;
const Id = @import("domain/shared.zig").id.Id;
const Money = @import("domain/shared.zig").money.Money;

/// Whether all its legs of the period are.
pub fn realized(self: Line) bool {
    for (self.legs) |leg| {
        if (!periods.isRealized(self.tx.*, leg)) return false;
    }
    return true;
}

pub fn counts(self: Show, line: Line) bool {
    return switch (self) {
        .realized => line.realized(),
        .both => true,
        .planned => !line.realized(),
    };
}

pub fn closingFigures(self: Figures) Money {
    return self.opening.plus(self.increases).plus(self.decreases);
}

/// What the line does to the balance of the scope.
pub fn value(self: *const Statement, ledger: *const Ledger, line: Line) Money {
    return self.valueOf(ledger, line, false).plus(self.valueOf(ledger, line, true));
}

/// The part of the line that is of reversals and refunds, or of the purchase.
pub fn valueOf(self: *const Statement, ledger: *const Ledger, line: Line, reversal: bool) Money {
    var total: Money = .zero;
    for (line.legs) |leg| {
        if (!self.holds(ledger, leg.account)) continue;
        if ((leg.kind != .purchase) == reversal) total = total.plus(periods.legEffect(ledger, leg));
    }
    return total;
}

/// Whether `account` is one of the scope or under one.
pub fn holds(self: *const Statement, ledger: *const Ledger, account: Id) bool {
    _ = ledger;
    return self.members.contains(account);
}

pub fn increases(self: *const Statement, ledger: *const Ledger) Money {
    return self.figures(ledger, .realized).increases;
}

pub fn decreases(self: *const Statement, ledger: *const Ledger) Money {
    return self.figures(ledger, .realized).decreases;
}

pub fn closing(self: *const Statement, ledger: *const Ledger) Money {
    return self.figures(ledger, .realized).closing();
}

/// The values of the lines `show` counts on each side of zero, purchase and reversal apart.
pub fn figures(self: *const Statement, ledger: *const Ledger, show: Show) Figures {
    var result: Figures = .{ .opening = if (show == .realized) self.opening else self.opening.plus(self.pending) };
    for (self.lines) |line| {
        if (!show.counts(line)) continue;
        for ([_]bool{ false, true }) |reversal| {
            const part = self.valueOf(ledger, line, reversal);
            switch (part.order(.zero)) {
                .gt => result.increases = result.increases.plus(part),
                .lt => result.decreases = result.decreases.plus(part),
                .eq => {},
            }
        }
    }
    return result;
}

/// The accounts of the line outside the scope.
pub fn counterparts(self: *const Statement, ledger: *const Ledger, a: Allocator, line: Line) Allocator.Error![]const Id {
    var result: std.array_hash_map.Auto(Id, void) = .empty;
    for (line.legs) |leg| {
        if (!self.holds(ledger, leg.account)) try result.put(a, leg.account, {});
    }
    return result.keys();
}

/// The accounts of the scope the line moves, in the order of its legs.
pub fn touched(self: *const Statement, ledger: *const Ledger, a: Allocator, line: Line) Allocator.Error![]const Id {
    var result: std.array_hash_map.Auto(Id, void) = .empty;
    for (line.legs) |leg| {
        if (self.holds(ledger, leg.account)) try result.put(a, leg.account, {});
    }
    return result.keys();
}
