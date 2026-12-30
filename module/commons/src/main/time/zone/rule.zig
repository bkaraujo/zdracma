//! The offset a rule of `TZ` gives at an instant, and the days of the year it names.
const std = @import("std");

const types = @import("time/zone/types.zig");

pub fn offset(self: types.Rule, instant: i64) i32 {
    const summer = self.summer orelse return self.standard;
    const year = yearOf(instant + self.standard);
    const start = summer.start.at(year) - self.standard;
    const end = summer.end.at(year) - summer.offset;
    // In the south the summer goes over the turn of the year.
    const inside = if (start < end) instant >= start and instant < end else instant >= start or instant < end;
    return if (inside) summer.offset else self.standard;
}

/// The instant of the change in `year`, in seconds since 1970-01-01, by the clock before it.
pub fn at(self: types.Change, year: i64) i64 {
    return self.day.of(year) * std.time.s_per_day + self.seconds;
}

/// Days since 1970-01-01.
pub fn of(self: types.Day, year: i64) i64 {
    const first = daysTo(year);
    switch (self) {
        .ordinal => |day| return first + day,
        .julian => |day| return first + day - 1 + @intFromBool(isLeap(year) and day >= 60),
        .month => |found| {
            const start = first + before(year, found.month);
            // 1970-01-01 was a Thursday.
            const lead = @mod(found.weekday - @mod(start + 4, 7), 7);
            const day = start + lead + (@as(i64, found.week) - 1) * 7;
            return if (day < first + before(year, found.month + 1)) day else day - 7;
        },
    }
}

fn isLeap(year: i64) bool {
    return @mod(year, 4) == 0 and (@mod(year, 100) != 0 or @mod(year, 400) == 0);
}

/// Days from 1970-01-01 to January 1st of `year`.
fn daysTo(year: i64) i64 {
    const past = year - 1;
    return past * 365 + @divFloor(past, 4) - @divFloor(past, 100) + @divFloor(past, 400) - 719_162;
}

/// Days of `year` before its `month`; 13 is the whole year.
fn before(year: i64, month: u8) i64 {
    const sums = [_]u16{ 0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334, 365 };
    return @as(i64, sums[month - 1]) + @intFromBool(month > 2 and isLeap(year));
}

fn yearOf(seconds: i64) i64 {
    const day = @divFloor(seconds, std.time.s_per_day);
    // Over by the leap days: one year at most, for the next thousand.
    var year = 1970 + @divFloor(day, 365);
    while (daysTo(year) > day) year -= 1;
    return year;
}
