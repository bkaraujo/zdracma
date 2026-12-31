//! Purchases in installments.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const charts = @import("domain/ledger/chart/types.zig");
const model = @import("domain/ledger/transaction/types.zig");
const Leg = model.Leg;
const Limit = @import("domain/shared.zig").limit.Limit;
const ids = @import("domain/shared.zig").id;
const money = @import("domain/shared.zig").money;

/// How many installments a purchase may have; paid at once is none of them.
pub const installment_count = Limit.of(.{ .id = "transaction.installments", .min = 2, .max = 999 });
pub const max = installment_count.max;

/// What `legs` shares: `amount` whole goes in the installments from `first` to `total`, out of `from` and into `to`.
pub const Purchase = struct {
    from: ids.Id,
    to: ids.Id,
    amount: money.Money,
    total: u16,
    first: u16 = 1,
    source: ids.Source,
};

/// The pair of legs of each installment from `first` to `total`.
pub fn legs(scratch: Allocator, purchase: Purchase) Allocator.Error![]Leg {
    const count = purchase.total - purchase.first + 1;
    const amounts = try scratch.alloc(money.Money, count);
    purchase.amount.split(count, amounts);
    const result = try scratch.alloc(Leg, 2 * @as(usize, count));
    for (amounts, 0..) |amount, i| {
        const number: u16 = @intCast(purchase.first + i);
        result[2 * i] = half(purchase, .outgoing, amount, number);
        result[2 * i + 1] = half(purchase, .incoming, amount, number);
    }
    return result;
}

fn half(purchase: Purchase, direction: model.Direction, amount: money.Money, number: u16) Leg {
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
