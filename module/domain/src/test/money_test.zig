const std = @import("std");
const money = @import("money.zig");
const messages = @import("messages.zig");

const expect = std.testing.expect;
const equal = std.testing.expectEqual;

test "checks the arithmetic" {
    try equal(@as(money.Cents, 3), try money.add(1, 2));
    try equal(@as(money.Cents, -1), try money.sub(1, 2));
    try equal(@as(money.Cents, -5), try money.negate(5));
    try equal(@as(money.Cents, 1_999_999_999_998), try money.sum(&.{ money.max_leg, money.max_leg }));
    try std.testing.expectError(error.Overflow, money.add(std.math.maxInt(i64), 1));
    try std.testing.expectError(error.Overflow, money.sub(std.math.minInt(i64), 1));
    try std.testing.expectError(error.Overflow, money.negate(std.math.minInt(i64)));
}

test "shares an amount, the cents left over in the first part" {
    var out: [8]money.Cents = undefined;
    money.split(10000, 3, out[0..3]);
    try std.testing.expectEqualSlices(money.Cents, &.{ 3334, 3333, 3333 }, out[0..3]);
    money.split(96000, 8, &out);
    for (out) |part| try equal(@as(money.Cents, 12000), part);
    money.split(2, 3, out[0..3]);
    try std.testing.expectEqualSlices(money.Cents, &.{ 2, 0, 0 }, out[0..3]);
}

test "rounds the average half up" {
    try equal(@as(money.Cents, 34), money.halfUp(101, 3));
    try equal(@as(money.Cents, 33), money.halfUp(100, 3));
    try equal(@as(money.Cents, 1), money.halfUp(1, 2));
    try equal(@as(money.Cents, -1), money.halfUp(-1, 2));
    try equal(@as(money.Cents, 0), money.halfUp(100, 0));
}

fn expectCents(file: []const u8, text: []const u8, cents: money.Cents) !void {
    try equal(cents, money.parse(text, file).done);
}

fn expectRefused(file: []const u8, text: []const u8, key: []const u8) !void {
    try std.testing.expectEqualStrings(key, money.parse(text, file).refused.key);
}

test "reads what is typed in pt-BR" {
    const catalog = try messages.load(std.testing.allocator, std.testing.io, "application.yaml");
    defer catalog.deinit(std.testing.allocator);
    const file = catalog.file(.pt_BR);
    try expectCents(file, "1.234,56", 123456);
    try expectCents(file, "1234,56", 123456);
    try expectCents(file, "1234.5", 123450);
    try expectCents(file, "1.234", 123400);
    try expectCents(file, "-10,00", -1000);
    try expectCents(file, "R$ 2,50", 250);
    try expectCents(file, "0.500", 50);
    try expectCents(file, "1.234.567,89", 123456789);
    try expectCents(file, "999999999999999", 99999999999999900);
    const long: []const u8 = &@as([70]u8, @splat('1'));
    for ([_][]const u8{ "", "-", "abc", "1.23.4", "1.2.3,00", "1.234,5.6", "0.500,00", "12.34,56", "1,", ",5", ".5", "5.", "1.a", "1234567890123456", long }) |text| {
        try expectRefused(file, text, "money.invalid");
    }
    try expectRefused(file, "1,234", "money.decimals");
    try expectCents(file, "1,500", 150);
}

test "reads what is typed in en-US and writes it back" {
    const catalog = try messages.load(std.testing.allocator, std.testing.io, "application.yaml");
    defer catalog.deinit(std.testing.allocator);
    const file = catalog.file(.en_US);
    try expectCents(file, "1,000.00", 100000);
    try expectRefused(file, "1.234,56", "money.invalid");
    var buffer: [32]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buffer);
    try money.write(&w, file, 123456);
    try std.testing.expectEqualStrings("R$1,234.56", w.buffered());
    try expect(money.parse(w.buffered(), file).done == 123456);
}
