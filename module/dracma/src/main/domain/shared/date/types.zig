//! The types of `shared/date`. The functions are in `calendar.zig`.

/// A day, month and day from 1. The type takes days that do not exist: `valid` tells.
pub const Date = struct { year: u16, month: u8, day: u8 };
/// A month of a year, from 1 to 12.
pub const YearMonth = struct { year: u16, month: u8 };

/// The last day `valid` takes.
pub const greatest: Date = .{ .year = 9999, .month = 12, .day = 31 };
