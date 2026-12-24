const std = @import("std");
const equal = std.testing.expectEqual;

const date = @import("domain/shared/date.zig");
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
    try equal(november, date.monthOf(d(2026, 11, 30)));
    try equal(@as(u8, 30), date.toI18n(d(2026, 9, 30)).day);
}

test "tells a date that exists" {
    try std.testing.expect(date.valid(d(2026, 12, 31)));
    for ([_]Date{ d(0, 1, 1), d(10000, 1, 1), d(2026, 0, 1), d(2026, 13, 1), d(2026, 4, 31), d(2026, 4, 0) }) |day| {
        try std.testing.expect(!date.valid(day));
    }
}
