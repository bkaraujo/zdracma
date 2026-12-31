//! The methods of a leg and of its direction.
const date = @import("commons/time.zig").date;
const types = @import("domain/ledger/transaction/types.zig");
const Direction = types.Direction;
const Leg = types.Leg;
const Id = @import("domain/shared.zig").id.Id;
const Money = @import("domain/shared.zig").money.Money;

pub fn opposite(self: Direction) Direction {
    return @enumFromInt(1 - @intFromEnum(self));
}

/// The installment, zero for what is paid at once.
pub fn number(self: Leg) u16 {
    return self.installment orelse 0;
}

/// The leg that undoes this one whole on `day`.
pub fn reversedOn(self: Leg, id: Id, day: date.Date) Leg {
    var result = self;
    result.id = id;
    result.direction = self.direction.opposite();
    result.due = day;
    result.kind = .reversal;
    return result;
}

/// The leg that gives back `part` of this one on `day`, without installment.
pub fn refundOf(self: Leg, id: Id, part: Money, day: date.Date) Leg {
    var result = self.reversedOn(id, day);
    result.amount = part;
    result.installment = null;
    result.kind = .refund;
    return result;
}
