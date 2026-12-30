//! The arithmetic of money: sums, comparisons, shares and percentages.
const std = @import("std");

const Money = @import("money/types.zig").Money;

pub fn of(cents: i64) Money {
    return .{ .cents = cents };
}

/// For amounts already bounded by the rules of who holds them: overflow is a bug.
pub fn plus(self: Money, other: Money) Money {
    return of(self.cents + other.cents);
}

pub fn minus(self: Money, other: Money) Money {
    return of(self.cents - other.cents);
}

/// The smallest amount there is, which has no opposite, becomes the largest.
pub fn negated(self: Money) Money {
    return of(0 -| self.cents);
}

/// For amounts from outside: overflow is an error.
pub fn add(self: Money, other: Money) error{Overflow}!Money {
    return of(try std.math.add(i64, self.cents, other.cents));
}

pub fn sub(self: Money, other: Money) error{Overflow}!Money {
    return of(try std.math.sub(i64, self.cents, other.cents));
}

pub fn negate(self: Money) error{Overflow}!Money {
    return of(try std.math.negate(self.cents));
}

pub fn sum(values: []const Money) error{Overflow}!Money {
    var total: Money = .zero;
    for (values) |value| total = try total.add(value);
    return total;
}

pub fn order(self: Money, other: Money) std.math.Order {
    return std.math.order(self.cents, other.cents);
}

pub fn eql(self: Money, other: Money) bool {
    return self.cents == other.cents;
}

pub fn isZero(self: Money) bool {
    return self.cents == 0;
}

pub fn isPositive(self: Money) bool {
    return self.cents > 0;
}

pub fn isNegative(self: Money) bool {
    return self.cents < 0;
}

pub fn magnitude(self: Money) Money {
    return if (self.isNegative()) self.negated() else self;
}

/// In `count` parts, truncated to the cent; what is left goes in the first one. In zero parts nothing is written.
pub fn split(self: Money, count: u16, out: []Money) void {
    if (count == 0) return;
    const base = @divTrunc(self.cents, count);
    @memset(out, of(base));
    out[0] = of(self.cents - base * (count - 1));
}

/// Divided by `count`, rounded half up (away from zero); zero parts give zero.
pub fn halfUp(self: Money, count: u32) Money {
    if (count == 0) return .zero;
    const quotient = @divTrunc(self.cents, count);
    const twice = @as(i128, @rem(self.cents, count)) * 2;
    if (@abs(twice) < count) return of(quotient);
    return of(quotient + std.math.sign(self.cents));
}

/// What this is of `whole` in hundredths of a percent (4950 is 49,50%), half up; 0 when `whole` is not above zero.
/// The only rounding of a percentage: every screen shows the same.
pub fn shareOf(self: Money, whole: Money) i64 {
    if (whole.cents <= 0) return 0;
    const twice = @as(i128, whole.cents) * 2;
    return std.math.lossyCast(i64, @divFloor(@as(i128, self.cents) * 20_000 + whole.cents, twice));
}
