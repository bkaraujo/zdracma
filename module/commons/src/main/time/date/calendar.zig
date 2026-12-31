//! The functions of `time/date`: what days there are, and the counting of days and months.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("time/date/types.zig");
const Date = types.Date;
const YearMonth = types.YearMonth;

pub fn valid(d: Date) bool {
    return validMonth(monthOf(d)) and d.day >= 1 and d.day <= daysIn(monthOf(d));
}

pub fn validMonth(m: YearMonth) bool {
    return m.year >= 1 and m.year <= types.greatest.year and m.month >= 1 and m.month <= 12;
}

pub fn daysIn(m: YearMonth) u8 {
    return switch (m.month) {
        4, 6, 9, 11 => 30,
        2 => if (std.time.epoch.isLeapYear(m.year)) 29 else 28,
        else => 31,
    };
}

/// Days since 1970-01-01 (the civil algorithm of Howard Hinnant).
pub fn serial(d: Date) i32 {
    const year: i32 = @as(i32, d.year) - @intFromBool(d.month <= 2);
    const era = @divFloor(year, 400);
    const year_of_era = year - era * 400;
    const from_march: i32 = @mod(@as(i32, d.month) + 9, 12);
    const day_of_year = @divTrunc(153 * from_march + 2, 5) + d.day - 1;
    const day_of_era = year_of_era * 365 + @divTrunc(year_of_era, 4) - @divTrunc(year_of_era, 100) + day_of_year;
    return era * 146097 + day_of_era - 719468;
}

pub fn fromSerial(days: i32) Date {
    const shifted = days + 719468;
    const era = @divFloor(shifted, 146097);
    const doe = shifted - era * 146097;
    const yoe = @divTrunc(doe - @divTrunc(doe, 1460) + @divTrunc(doe, 36524) - @divTrunc(doe, 146096), 365);
    const day_of_year = doe - (365 * yoe + @divTrunc(yoe, 4) - @divTrunc(yoe, 100));
    const from_march = @divTrunc(5 * day_of_year + 2, 153);
    const month = @mod(from_march + 2, 12) + 1;
    return .{
        .year = @intCast(yoe + era * 400 + @intFromBool(month <= 2)),
        .month = @intCast(month),
        .day = @intCast(day_of_year - @divTrunc(153 * from_march + 2, 5) + 1),
    };
}

/// The day limited to the last one of the month, as `LocalDate.plusMonths`.
pub fn addMonths(d: Date, months: i32) Date {
    const month = plus(monthOf(d), months);
    return .{ .year = month.year, .month = month.month, .day = @min(d.day, daysIn(month)) };
}

/// The day `serial` counts as `days`, which came from outside: null out of the years 1 to 9999.
pub fn ofSerial(days: i32) ?Date {
    const least = comptime serial(.{ .year = 1, .month = 1, .day = 1 });
    const most = comptime serial(types.greatest);
    return if (days < least or days > most) null else fromSerial(days);
}

/// 0 is Sunday.
pub fn weekday(d: Date) u8 {
    return @intCast(@mod(serial(d) + 4, 7));
}

/// Out of what a year holds it stays in the first or the last day there is, as `plus`.
pub fn addDays(d: Date, days: i32) Date {
    const least = comptime serial(.{ .year = 0, .month = 1, .day = 1 });
    const most = comptime serial(.{ .year = std.math.maxInt(u16), .month = 12, .day = 31 });
    return fromSerial(std.math.clamp(serial(d) +| days, least, most));
}

pub fn order(a: Date, b: Date) std.math.Order {
    return std.math.order(serial(a), serial(b));
}

pub fn eql(a: Date, b: Date) bool {
    return order(a, b) == .eq;
}

pub fn monthOf(d: Date) YearMonth {
    return .{ .year = d.year, .month = d.month };
}

pub fn first(m: YearMonth) Date {
    return .{ .year = m.year, .month = m.month, .day = 1 };
}

pub fn last(m: YearMonth) Date {
    return .{ .year = m.year, .month = m.month, .day = daysIn(m) };
}

/// Out of what a year holds it stays in the first or the last month there is: neither is of the years 1 to 9999, so
/// `valid` refuses it.
pub fn plus(m: YearMonth, months: i32) YearMonth {
    return fromMonthSerial(std.math.clamp(monthSerial(m) +| months, 0, @as(i32, std.math.maxInt(u16)) * 12 + 11));
}

/// Months from `a` to `b`.
pub fn until(a: YearMonth, b: YearMonth) i32 {
    return monthSerial(b) - monthSerial(a);
}

/// `span` months in sequence, from `start` on.
pub fn monthsFrom(a: Allocator, start: YearMonth, span: u16) Allocator.Error![]const YearMonth {
    const result = try a.alloc(YearMonth, span);
    for (result, 0..) |*month, i| month.* = plus(start, @intCast(i));
    return result;
}

/// Months since January of the year 0.
pub fn monthSerial(m: YearMonth) i32 {
    return @as(i32, m.year) * 12 + m.month - 1;
}

pub fn fromMonthSerial(months: i32) YearMonth {
    return .{ .year = @intCast(@divFloor(months, 12)), .month = @intCast(@mod(months, 12) + 1) };
}
