//! The types of `money`. The functions are in the other files of the directory; a type names the ones that are its methods.
const arithmetic = @import("money/arithmetic.zig");
const writing = @import("money/writing.zig");

/// An amount in cents, which may be negative. It does not say its currency: the symbol is of the language.
pub const Money = struct {
    cents: i64,

    pub const zero: Money = .{ .cents = 0 };

    pub const ParseError = error{ Invalid, TooManyDecimals };

    pub const of = arithmetic.of;
    pub const plus = arithmetic.plus;
    pub const minus = arithmetic.minus;
    pub const negated = arithmetic.negated;
    pub const add = arithmetic.add;
    pub const sub = arithmetic.sub;
    pub const negate = arithmetic.negate;
    pub const sum = arithmetic.sum;
    pub const order = arithmetic.order;
    pub const eql = arithmetic.eql;
    pub const isZero = arithmetic.isZero;
    pub const isPositive = arithmetic.isPositive;
    pub const isNegative = arithmetic.isNegative;
    pub const magnitude = arithmetic.magnitude;
    pub const split = arithmetic.split;
    pub const halfUp = arithmetic.halfUp;
    pub const shareOf = arithmetic.shareOf;

    pub const write = writing.write;
    pub const parse = writing.parse;
};

/// Those of the language: `decimal` before the cents, `grouping` between the thousands.
pub const Separators = struct { decimal: u8, grouping: u8 };

/// An unsigned amount as typed: `integer` may still have its separators; `fraction` is empty when there is none.
pub const Parts = struct { integer: []const u8, fraction: []const u8 };
