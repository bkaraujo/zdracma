const std = @import("std");
const equal = std.testing.expectEqual;

const date = @import("time.zig").date;
const Date = date.Date;

fn d(year: u16, month: u8, day: u8) Date {
    return .{ .year = year, .month = month, .day = day };
}

test "adds months limiting the day to the end of the month" {
    try equal(d(2026, 2, 28), date.addMonths(d(2026, 1, 31), 1));
    try equal(d(2024, 2, 29), date.addMonths(d(2024, 1, 31), 1));
    try equal(d(2026, 2, 28), date.addMonths(d(2026, 3, 31), -1));
    try equal(d(2027, 1, 10), date.addMonths(d(2026, 11, 10), 2));
    try equal(d(2026, 9, 8), date.addMonths(d(2026, 11, 8), -2));
    try equal(d(2026, 4, 30), date.addMonths(d(2026, 3, 31), 1));
}

test "counts the days from 1970 and back" {
    try equal(@as(i32, 0), date.serial(d(1970, 1, 1)));
    try equal(@as(i32, 11017), date.serial(d(2000, 3, 1)));
    try equal(@as(i32, -1), date.serial(d(1969, 12, 31)));
    var days: i32 = -719_000;
    while (days < 800_000) : (days += 997) try equal(days, date.serial(date.fromSerial(days)));
    for ([_]Date{ d(1, 1, 1), d(1900, 2, 28), d(2000, 2, 29), d(9999, 12, 31), d(2026, 3, 1) }) |day| {
        try equal(day, date.fromSerial(date.serial(day)));
    }
    try equal(std.math.Order.lt, date.order(d(2026, 1, 1), d(2026, 1, 2)));
}

test "handles months" {
    const november: date.YearMonth = .{ .year = 2026, .month = 11 };
    try equal(@as(i32, 2), date.until(november, .{ .year = 2027, .month = 1 }));
    try equal(date.YearMonth{ .year = 2027, .month = 1 }, date.plus(november, 2));
    try equal(date.YearMonth{ .year = 0, .month = 1 }, date.plus(.{ .year = 1, .month = 1 }, -20));
    try equal(date.YearMonth{ .year = 65535, .month = 12 }, date.plus(november, std.math.maxInt(i32)));
    try std.testing.expect(!date.valid(date.addMonths(d(1, 1, 31), -13)));
    try equal(d(2026, 11, 1), date.first(november));
    try equal(d(2026, 2, 28), date.last(.{ .year = 2026, .month = 2 }));
    try equal(d(2024, 2, 29), date.last(.{ .year = 2024, .month = 2 }));
    try equal(@as(u8, 28), date.daysIn(.{ .year = 1900, .month = 2 }));
    try equal(@as(u8, 29), date.daysIn(.{ .year = 2000, .month = 2 }));
    try equal(november, date.monthOf(d(2026, 11, 30)));
    try equal(november, date.fromMonthSerial(date.monthSerial(november)));
    const months = try date.monthsFrom(std.testing.allocator, november, 3);
    defer std.testing.allocator.free(months);
    try std.testing.expectEqualSlices(date.YearMonth, &.{ november, .{ .year = 2026, .month = 12 }, .{ .year = 2027, .month = 1 } }, months);
}

test "tells a date that exists" {
    try std.testing.expect(date.valid(d(2026, 12, 31)));
    for ([_]Date{ d(0, 1, 1), d(10000, 1, 1), d(2026, 0, 1), d(2026, 13, 1), d(2026, 4, 31), d(2026, 4, 0) }) |day| {
        try std.testing.expect(!date.valid(day));
    }
}

test "reads a day from outside only when it exists" {
    try equal(@as(?Date, d(1, 1, 1)), date.ofSerial(-719162));
    try equal(@as(?Date, d(9999, 12, 31)), date.ofSerial(2932896));
    for ([_]i32{ -719163, 2932897, std.math.minInt(i32), std.math.maxInt(i32) }) |days| try equal(@as(?Date, null), date.ofSerial(days));
}

test "counts days away and the day of the week" {
    try equal(d(2027, 1, 1), date.addDays(d(2026, 12, 31), 1));
    try equal(d(2024, 2, 29), date.addDays(d(2024, 3, 1), -1));
    try std.testing.expect(!date.valid(date.addDays(d(1, 1, 1), std.math.minInt(i32))));
    try std.testing.expect(!date.valid(date.addDays(d(9999, 12, 31), std.math.maxInt(i32))));
    try equal(@as(u8, 2), date.weekday(d(2026, 12, 15)));
    try equal(@as(u8, 4), date.weekday(d(1970, 1, 1)));
    try std.testing.expect(date.eql(d(2026, 1, 1), d(2026, 1, 1)) and !date.eql(d(2026, 1, 1), d(2026, 1, 2)));
}

test "a range has both ends, and widens to a day out of it" {
    const months: date.Months = .ofYear(2026);
    const year = months.days();
    try equal(date.Range{ .first = d(2026, 1, 1), .last = d(2026, 12, 31) }, year);
    try std.testing.expect(year.contains(d(2026, 1, 1)) and year.contains(d(2026, 12, 31)));
    try std.testing.expect(!year.contains(d(2025, 12, 31)) and !year.contains(d(2027, 1, 1)));
    try equal(year, year.widened(d(2026, 6, 1)));
    try equal(date.Range{ .first = d(2025, 6, 1), .last = d(2027, 6, 1) }, year.widened(d(2025, 6, 1)).widened(d(2027, 6, 1)));
}

test "days are written and read back; what is not a date is not read" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("05/03/2026", try date.text(a, d(2026, 3, 5)));
    try std.testing.expectEqualStrings("0007-03-09", try date.iso(a, d(7, 3, 9)));
    try equal(@as(?Date, d(2026, 12, 15)), date.parse("15/12/2026"));
    try equal(@as(?Date, d(2024, 2, 29)), date.parse(" 29/2/2024 "));
    const wrong = [_][]const u8{
        "29/02/2023", "31/04/2026", "0/1/2026", "1/13/2026", "1/0/2026", "1/1/999", "1/1/2026/1",
        "1/1",        "",           "a/1/2026", "123/1/2026", "/1/2026", "1//2026", "1/1/",
    };
    for (wrong) |text| try equal(@as(?Date, null), date.parse(text));
    try equal(@as(?Date, d(2026, 2, 28)), date.parseIso("2026-02-28"));
    const broken = [_][]const u8{ "2026-02-30", "2026/02/28", "2026-02/28", "2026-2-28", "20x6-02-28", "2026-x2-28", "2026-02-x8", "0000-01-01" };
    for (broken) |text| try equal(@as(?Date, null), date.parseIso(text));
}
