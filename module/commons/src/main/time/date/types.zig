//! The types of `time/date`. The functions are in the other files of the directory; a type names the ones that are its
//! methods.
const ranges = @import("time/date/range.zig");

/// A day, month and day from 1. The type takes days that do not exist: `valid` tells.
pub const Date = struct { year: u16, month: u8, day: u8 };
/// A month of a year, from 1 to 12.
pub const YearMonth = struct { year: u16, month: u8 };

/// The last day `valid` takes.
pub const greatest: Date = .{ .year = 9999, .month = 12, .day = 31 };

/// The days from `first` to `last`, both included.
pub const Range = struct {
    first: Date,
    last: Date,

    pub const contains = ranges.contains;
    pub const widened = ranges.widened;
};

/// The months from `first` to `last`, both included.
pub const Months = struct {
    first: YearMonth,
    last: YearMonth,

    pub const ofYear = ranges.ofYear;
    pub const days = ranges.days;
};
