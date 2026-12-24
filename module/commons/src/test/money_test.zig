const std = @import("std");
const equal = std.testing.expectEqual;

const Money = @import("money.zig").Money;

const pt_br =
    \\format.currency.symbol=R$
    \\format.number.thousands=.
    \\format.number.decimal=,
    \\format.money={symbol} {amount}
;
const en_us =
    \\format.currency.symbol=R$
    \\format.number.thousands=,
    \\format.number.decimal=.
    \\format.money={symbol}{amount}
;

fn expectParts(expected: []const i64, parts: []const Money) !void {
    for (expected, parts) |cents, part| try equal(cents, part.cents);
}

test "does the arithmetic" {
    const one: Money = .of(1);
    const two: Money = .of(2);
    try equal(Money.of(3), one.plus(two));
    try equal(Money.of(-1), one.minus(two));
    try equal(Money.of(-2), two.negated());
    try equal(two, two.negated().magnitude());
    try equal(one, one.magnitude());
    try equal(Money.of(3), try one.add(two));
    try equal(Money.of(-1), try one.sub(two));
    try equal(Money.of(-5), try Money.of(5).negate());
    try equal(Money.of(3), try Money.sum(&.{ one, two }));
    const max: Money = .of(std.math.maxInt(i64));
    const min: Money = .of(std.math.minInt(i64));
    try std.testing.expectError(error.Overflow, max.add(one));
    try std.testing.expectError(error.Overflow, min.sub(one));
    try std.testing.expectError(error.Overflow, min.negate());
    try equal(max, min.negated());
    try equal(max, min.magnitude());
    try std.testing.expectError(error.Overflow, Money.sum(&.{ max, one }));
}

test "compares" {
    try equal(std.math.Order.lt, Money.of(1).order(.of(2)));
    try std.testing.expect(Money.zero.eql(.of(0)) and Money.zero.isZero());
    try std.testing.expect(Money.of(1).isPositive() and !Money.zero.isPositive());
    try std.testing.expect(Money.of(-1).isNegative() and !Money.zero.isNegative());
}

test "shares an amount, the cents left over in the first part" {
    var out: [8]Money = undefined;
    Money.of(10000).split(3, out[0..3]);
    try expectParts(&.{ 3334, 3333, 3333 }, out[0..3]);
    Money.of(96000).split(8, &out);
    for (out) |part| try equal(Money.of(12000), part);
    Money.of(2).split(3, out[0..3]);
    try expectParts(&.{ 2, 0, 0 }, out[0..3]);
    Money.of(2).split(0, out[0..0]);
}

test "rounds the average half up" {
    try equal(Money.of(34), Money.of(101).halfUp(3));
    try equal(Money.of(33), Money.of(100).halfUp(3));
    try equal(Money.of(1), Money.of(1).halfUp(2));
    try equal(Money.of(-1), Money.of(-1).halfUp(2));
    try equal(Money.zero, Money.of(100).halfUp(0));
}

test "reads what is typed in pt-BR" {
    const accepted = [_]struct { []const u8, i64 }{
        .{ "1.234,56", 123456 },     .{ "1234,56", 123456 },          .{ "1234.5", 123450 },
        .{ "1.234", 123400 },        .{ "-10,00", -1000 },            .{ "R$ 2,50", 250 },
        .{ "R$\u{00A0}2,50", 250 },  .{ "0.500", 50 },                .{ "1.234.567,89", 123456789 },
        .{ "-R$ 10,00", -1000 },     .{ "R$ -10,00", -1000 },         .{ "-R$\u{00A0}10,00", -1000 },
        .{ "1,500", 150 },           .{ "999999999999999", 99999999999999900 },
    };
    for (accepted) |case| try equal(Money.of(case[1]), try Money.parse(case[0], pt_br));
    const long: []const u8 = &@as([70]u8, @splat('1'));
    for ([_][]const u8{ "", "-", "abc", "1.23.4", "1.2.3,00", "1.234,5.6", "0.500,00", "12.34,56", "1,", ",5", ".5", "5.", "1.a", "1234567890123456", long }) |text| {
        try std.testing.expectError(error.Invalid, Money.parse(text, pt_br));
    }
    try std.testing.expectError(error.TooManyDecimals, Money.parse("1,234", pt_br));
}

test "reads what is typed in en-US and writes it back" {
    try equal(Money.of(100000), try Money.parse("1,000.00", en_us));
    try std.testing.expectError(error.Invalid, Money.parse("1.234,56", en_us));
    var buffer: [32]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try Money.of(123456).write(&w, en_us);
    try std.testing.expectEqualStrings("R$1,234.56", w.buffered());
    try equal(Money.of(123456), try Money.parse(w.buffered(), en_us));
}

test "a share is in hundredths of a percent, half up, and never past what they hold" {
    try equal(@as(i64, 4950), Money.of(495).shareOf(.of(1000)));
    try equal(@as(i64, 6667), Money.of(2).shareOf(.of(3)));
    try equal(@as(i64, 3333), Money.of(1).shareOf(.of(3)));
    try equal(@as(i64, 1), Money.of(1).shareOf(.of(20_000)));
    try equal(@as(i64, -6667), Money.of(-2).shareOf(.of(3)));
    try equal(@as(i64, 0), Money.of(5).shareOf(.zero));
    try equal(@as(i64, 0), Money.of(5).shareOf(.of(-10)));
    try equal(@as(i64, std.math.maxInt(i64)), Money.of(std.math.maxInt(i64)).shareOf(.of(1)));
}
