//! The methods of the ranges of days and of months.
const calendar = @import("time/date/calendar.zig");
const types = @import("time/date/types.zig");
const Date = types.Date;
const Months = types.Months;
const Range = types.Range;

pub fn contains(self: Range, day: Date) bool {
    return calendar.order(day, self.first) != .lt and calendar.order(day, self.last) != .gt;
}

/// The range that reaches `day` too.
pub fn widened(self: Range, day: Date) Range {
    return .{
        .first = if (calendar.order(day, self.first) == .lt) day else self.first,
        .last = if (calendar.order(day, self.last) == .gt) day else self.last,
    };
}

pub fn ofYear(year: u16) Months {
    return .{ .first = .{ .year = year, .month = 1 }, .last = .{ .year = year, .month = 12 } };
}

pub fn days(self: Months) Range {
    return .{ .first = calendar.first(self.first), .last = calendar.last(self.last) };
}
