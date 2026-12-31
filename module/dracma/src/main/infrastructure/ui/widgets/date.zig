//! Calendar dates (proleptic Gregorian), written the Brazilian way (`15/12/2026`).
const std = @import("std");

const messages = @import("domain/shared.zig").messages;

/// The names of the months, January first, as the title of the calendar shows them.
pub const months = [12][]const u8{
    messages.text("widgets.month.1"),
    messages.text("widgets.month.2"),
    messages.text("widgets.month.3"),
    messages.text("widgets.month.4"),
    messages.text("widgets.month.5"),
    messages.text("widgets.month.6"),
    messages.text("widgets.month.7"),
    messages.text("widgets.month.8"),
    messages.text("widgets.month.9"),
    messages.text("widgets.month.10"),
    messages.text("widgets.month.11"),
    messages.text("widgets.month.12"),
};

/// Sunday first.
pub const weekdays = [7][]const u8{
    messages.text("widgets.weekday.0"),
    messages.text("widgets.weekday.1"),
    messages.text("widgets.weekday.2"),
    messages.text("widgets.weekday.3"),
    messages.text("widgets.weekday.4"),
    messages.text("widgets.weekday.5"),
    messages.text("widgets.weekday.6"),
};

/// A day of the calendar, as the date field and its calendar count it.
pub const Date = struct {
    year: i32,
    /// 1 to 12.
    month: u8,
    /// 1 to the month's days.
    day: u8,

    /// Days since 1970-01-01.
    pub fn serial(self: Date) i64 {
        const shifted: i64 = if (self.month <= 2) @as(i64, self.year) - 1 else self.year;
        const era = @divFloor(shifted, 400);
        const year_of_era = shifted - era * 400;
        const month: i64 = self.month;
        const day_of_year = @divFloor(153 * (if (month > 2) month - 3 else month + 9) + 2, 5) + self.day - 1;
        const day_of_era = year_of_era * 365 + @divFloor(year_of_era, 4) - @divFloor(year_of_era, 100) + day_of_year;
        return era * 146097 + day_of_era - 719468;
    }

    pub fn fromSerial(days: i64) Date {
        const shifted = days + 719468;
        const era = @divFloor(shifted, 146097);
        const day_of_era = shifted - era * 146097;
        const year_of_era = @divFloor(day_of_era - @divFloor(day_of_era, 1460) + @divFloor(day_of_era, 36524) - @divFloor(day_of_era, 146096), 365);
        const day_of_year = day_of_era - (365 * year_of_era + @divFloor(year_of_era, 4) - @divFloor(year_of_era, 100));
        const position = @divFloor(5 * day_of_year + 2, 153);
        const day: u8 = @intCast(day_of_year - @divFloor(153 * position + 2, 5) + 1);
        const month: u8 = @intCast(if (position < 10) position + 3 else position - 9);
        const year = year_of_era + era * 400 + @intFromBool(month <= 2);
        return .{ .year = @intCast(year), .month = month, .day = day };
    }

    /// 0 is Sunday.
    pub fn weekday(self: Date) u8 {
        return @intCast(@mod(self.serial() + 4, 7));
    }

    pub fn addDays(self: Date, days: i64) Date {
        return fromSerial(self.serial() + days);
    }

    /// The same day `count` months away, or that month's last day.
    pub fn addMonths(self: Date, count: i32) Date {
        const index = @as(i64, self.year) * 12 + self.month - 1 + count;
        const year: i32 = @intCast(@divFloor(index, 12));
        const month: u8 = @intCast(@mod(index, 12) + 1);
        return .{ .year = year, .month = month, .day = @min(self.day, daysIn(year, month)) };
    }

    pub fn first(self: Date) Date {
        return .{ .year = self.year, .month = self.month, .day = 1 };
    }

    /// `dd/mm/aaaa`; years past 9999 or before 0 are clamped.
    pub fn format(self: Date, buffer: *[10]u8) []const u8 {
        const year: u32 = @intCast(std.math.clamp(self.year, 0, 9999));
        two(buffer[0..2], self.day);
        buffer[2] = '/';
        two(buffer[3..5], self.month);
        buffer[5] = '/';
        two(buffer[6..8], @intCast(year / 100));
        two(buffer[8..10], @intCast(year % 100));
        return buffer;
    }
};

fn two(out: *[2]u8, value: u8) void {
    out[0] = '0' + value / 10;
    out[1] = '0' + value % 10;
}

pub fn leap(year: i32) bool {
    return @mod(year, 4) == 0 and (@mod(year, 100) != 0 or @mod(year, 400) == 0);
}

pub fn daysIn(year: i32, month: u8) u8 {
    const lengths = [12]u8{ 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 };
    if (month == 2 and leap(year)) return 29;
    return lengths[month - 1];
}

/// `d/m/aaaa` (one or two digits for day and month, four for the year); null when it is not a real date.
pub fn parse(text: []const u8) ?Date {
    var parts = std.mem.splitScalar(u8, std.mem.trim(u8, text, " "), '/');
    const day = number(parts.next(), 2) orelse return null;
    const month = number(parts.next(), 2) orelse return null;
    const year = number(parts.next(), 4) orelse return null;
    if (parts.next() != null or year < 1000) return null;
    if (month < 1 or month > 12) return null;
    const year_value: i32 = @intCast(year);
    if (day < 1 or day > daysIn(year_value, @intCast(month))) return null;
    return .{ .year = year_value, .month = @intCast(month), .day = @intCast(day) };
}

fn number(part: ?[]const u8, most: usize) ?u32 {
    const digits = part orelse return null;
    if (digits.len == 0 or digits.len > most) return null;
    var value: u32 = 0;
    for (digits) |char| {
        if (!std.ascii.isDigit(char)) return null;
        value = value * 10 + (char - '0');
    }
    return value;
}
