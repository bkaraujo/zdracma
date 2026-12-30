//! The type of `i18n/format`, and the keys its functions read. The functions are in `format.zig`.
const formats = @import("i18n/format/format.zig");

/// A civil date; `month` from 1 to 12.
pub const Date = struct { year: u16, month: u8, day: u8 = 1 };

/// The keys of the full names of the months, January first.
pub const month_names = formats.numbered("format.month.");
/// The keys of the short names of the months, January first.
pub const month_shorts = formats.numbered("format.month.short.");

/// The keys every message file has to have.
pub const keys = [_][]const u8{
    "format.money",          "format.currency.symbol", "format.number.thousands",
    "format.number.decimal", "format.date",            "format.year_month",
    "format.day_month",
} ++ month_names ++ month_shorts;
