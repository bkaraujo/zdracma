//! Civil dates and months, without time zone. Years from 1 to 9999.
const std = @import("std");

const i18n = @import("commons/i18n.zig");

/// A day, month and day from 1. The type takes days that do not exist: `valid` tells.
pub const Date = struct { year: u16, month: u8, day: u8 };
/// A month of a year, from 1 to 12.
pub const YearMonth = struct { year: u16, month: u8 };

/// The last day `valid` takes.
pub const greatest: Date = .{ .year = 9999, .month = 12, .day = 31 };

pub fn valid(d: Date) bool {
    if (d.year < 1 or d.year > 9999) return false;
    if (d.month < 1 or d.month > 12) return false;
    return d.day >= 1 and d.day <= daysIn(.{ .year = d.year, .month = d.month });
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

pub fn order(a: Date, b: Date) std.math.Order {
    return std.math.order(serial(a), serial(b));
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
    const total = std.math.clamp(index(m) +| months, 0, @as(i32, std.math.maxInt(u16)) * 12 + 11);
    return .{ .year = @intCast(@divFloor(total, 12)), .month = @intCast(@mod(total, 12) + 1) };
}

/// Months from `a` to `b`.
pub fn until(a: YearMonth, b: YearMonth) i32 {
    return index(b) - index(a);
}

pub fn toI18n(d: Date) i18n.format.Date {
    return .{ .year = d.year, .month = d.month, .day = d.day };
}

fn index(m: YearMonth) i32 {
    return @as(i32, m.year) * 12 + m.month - 1;
}
