//! Purchases in installments.
const std = @import("std");
const ids = @import("id.zig");
const money = @import("money.zig");
const date = @import("date.zig");
const model = @import("accounting/transaction.zig");
const charts = @import("accounting/chart.zig");
const Allocator = std.mem.Allocator;
const Leg = model.Leg;

pub const max = 999;

pub const Purchase = struct {
    from: ids.Id,
    to: ids.Id,
    amount: money.Cents,
    total: u16,
    first: u16 = 1,
    source: ids.Source,
};

/// The pair of legs of each installment from `first` to `total`.
pub fn legs(scratch: Allocator, purchase: Purchase) Allocator.Error![]Leg {
    const count = purchase.total - purchase.first + 1;
    const amounts = try scratch.alloc(money.Cents, count);
    money.split(purchase.amount, count, amounts);
    const result = try scratch.alloc(Leg, 2 * @as(usize, count));
    for (amounts, 0..) |amount, i| {
        const number: u16 = @intCast(purchase.first + i);
        result[2 * i] = half(purchase, .outgoing, amount, number);
        result[2 * i + 1] = half(purchase, .incoming, amount, number);
    }
    return result;
}

fn half(purchase: Purchase, direction: model.Direction, amount: money.Cents, number: u16) Leg {
    const account = if (direction == .outgoing) purchase.from else purchase.to;
    return .{ .id = purchase.source.next(), .account = account, .direction = direction, .amount = amount, .installment = number };
}

pub fn due(purchased: date.Date, installment: u16) date.Date {
    return date.addMonths(purchased, @as(i32, installment) - 1);
}

/// The day of the purchase seen on `seen` as installment `installment`.
pub fn postedOn(seen: date.Date, installment: u16) date.Date {
    return date.addMonths(seen, 1 - @as(i32, installment));
}

/// Whether what pays is a card.
pub fn onCredit(chart: *const charts.Chart, paid: []const Leg) bool {
    for (paid) |leg| {
        if (leg.direction == .incoming) continue;
        if (chart.get(leg.account).type == .credit) return true;
    }
    return false;
}
