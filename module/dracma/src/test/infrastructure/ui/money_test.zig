const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;

const uis = @import("infrastructure/ui/toolkit/ui.zig");
const moneys = @import("infrastructure/ui/widgets/money.zig");
const screens = @import("support/screen.zig");
const Screen = screens.Screen;

test "amounts are written with dots between thousands and a comma before the cents" {
    var buffer: moneys.Buffer = undefined;
    try same("0,00", moneys.format(&buffer, 0));
    try same("0,05", moneys.format(&buffer, 5));
    try same("999,99", moneys.format(&buffer, 99_999));
    try same("1.000,00", moneys.format(&buffer, 100_000));
    try same("-1.234,56", moneys.format(&buffer, -123_456));
    try same("123.456,78", moneys.format(&buffer, 12_345_678));
    try same("1.234.567,89", moneys.format(&buffer, 123_456_789));
    try same("-92.233.720.368.547.758,08", moneys.format(&buffer, std.math.minInt(i64)));
}

test "amounts written by a person are read; anything else is not" {
    try equal(@as(?i64, -123_456), moneys.parse("R$ -1.234,56"));
    try equal(@as(?i64, 123_450), moneys.parse("1234,5"));
    try equal(@as(?i64, 1_200), moneys.parse("12"));
    try equal(@as(?i64, 7), moneys.parse(" 0,07 "));
    try equal(@as(?i64, 50), moneys.parse(",5"));
    try equal(moneys.limit, moneys.parse("9.999.999.999,99").?);
    try equal(@as(?i64, null), moneys.parse(""));
    try equal(@as(?i64, null), moneys.parse("R$"));
    try equal(@as(?i64, null), moneys.parse("abc"));
    try equal(@as(?i64, null), moneys.parse("1,2,3"));
    try equal(@as(?i64, null), moneys.parse("1,234"));
    // A dot alone starts the cents when it cannot part thousands.
    try equal(@as(?i64, 123_456), moneys.parse("1234.56"));
    try equal(@as(?i64, 150), moneys.parse("R$ 1.5 "));
    try equal(@as(?i64, 123_400), moneys.parse("1.234"));
    try equal(@as(?i64, 123_456_700), moneys.parse("1.234.567"));
    try equal(@as(?i64, null), moneys.parse("1,234.56"));
    try equal(@as(?i64, null), moneys.parse("10.000.000.000,00"));
    try equal(@as(?i64, null), moneys.parse("99999999999999999999999999"));
}

const field_id = uis.Id.root.child("amount");

fn moneyFrame(screen: *Screen, cents: *i64, options: moneys.Options) !moneys.Result {
    try screen.begin();
    const result = try moneys.money(&screen.ui, &screen.theme, .{ .name = "amount" }, cents, options);
    _ = try screen.end();
    return result;
}

fn typed(screen: *Screen, text: []const u8) !void {
    try screen.feed(.{ .text = text });
}

test "the money field types like a calculator once it has the keyboard" {
    var screen: Screen = undefined;
    try screen.init(240, 40);
    defer screen.deinit();
    var cents: i64 = 0;
    try typed(&screen, "5");
    var result = try moneyFrame(&screen, &cents, .{});
    try expect(!result.changed and !result.focused);
    try screen.key(.tab, .{});
    _ = try moneyFrame(&screen, &cents, .{});
    try typed(&screen, "123x");
    result = try moneyFrame(&screen, &cents, .{});
    try expect(result.changed and result.focused);
    try equal(@as(i64, 123), cents);
    try typed(&screen, "-");
    _ = try moneyFrame(&screen, &cents, .{});
    try equal(@as(i64, -123), cents);
    try typed(&screen, "4");
    _ = try moneyFrame(&screen, &cents, .{});
    try equal(@as(i64, -1234), cents);
    try typed(&screen, "+");
    _ = try moneyFrame(&screen, &cents, .{});
    try equal(@as(i64, 1234), cents);
    try screen.key(.backspace, .{});
    try screen.key(.enter, .{});
    try screen.key(.escape, .{});
    result = try moneyFrame(&screen, &cents, .{});
    try expect(result.changed and result.submitted);
    try equal(@as(i64, 123), cents);
    try screen.key(.delete, .{});
    try screen.key(.delete, .{});
    result = try moneyFrame(&screen, &cents, .{});
    try equal(@as(i64, 0), cents);
    cents = moneys.limit;
    try typed(&screen, "9");
    result = try moneyFrame(&screen, &cents, .{});
    try expect(!result.changed);
    try equal(moneys.limit, cents);
}

test "unsigned, the field takes no minus; Control+C copies, Control+V reads an amount" {
    var screen: Screen = undefined;
    try screen.init(240, 40);
    defer screen.deinit();
    var cents: i64 = 250;
    _ = try moneyFrame(&screen, &cents, .{ .signed = false });
    try screen.key(.tab, .{});
    _ = try moneyFrame(&screen, &cents, .{ .signed = false });
    try typed(&screen, "-");
    try screen.shortcut('c');
    try screen.shortcut('v');
    try screen.shortcut('z');
    try screen.feed(.{ .key = .{ .key = .character, .codepoint = 'q' } });
    var result = try moneyFrame(&screen, &cents, .{ .signed = false });
    try expect(!result.changed);
    try equal(@as(i64, 250), cents);
    try same("2,50", screen.ui.clipboard.copy.?);
    try expect(screen.ui.clipboard.paste);
    try screen.feed(.{ .paste = "R$ -1.000,00" });
    result = try moneyFrame(&screen, &cents, .{ .signed = false });
    try expect(result.changed);
    try equal(@as(i64, 100_000), cents);
    try screen.feed(.{ .paste = "mil" });
    result = try moneyFrame(&screen, &cents, .{ .signed = false });
    try expect(!result.changed);
    try screen.feed(.{ .paste = "-3" });
    _ = try moneyFrame(&screen, &cents, .{});
    try equal(@as(i64, -300), cents);
}
