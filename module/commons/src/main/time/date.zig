//! Civil dates and months, without time zone, and ranges of them. Years from 1 to 9999.
//!
//! The interface of `time/date/`, read as `time.date`.
const calendar = @import("time/date/calendar.zig");
pub const addDays = calendar.addDays;
pub const addMonths = calendar.addMonths;
pub const daysIn = calendar.daysIn;
pub const eql = calendar.eql;
pub const first = calendar.first;
pub const fromMonthSerial = calendar.fromMonthSerial;
pub const fromSerial = calendar.fromSerial;
pub const last = calendar.last;
pub const monthOf = calendar.monthOf;
pub const monthSerial = calendar.monthSerial;
pub const monthsFrom = calendar.monthsFrom;
pub const ofSerial = calendar.ofSerial;
pub const order = calendar.order;
pub const plus = calendar.plus;
pub const serial = calendar.serial;
pub const until = calendar.until;
pub const valid = calendar.valid;
pub const validMonth = calendar.validMonth;
pub const weekday = calendar.weekday;
const texts = @import("time/date/text.zig");
pub const iso = texts.iso;
pub const parse = texts.parse;
pub const parseIso = texts.parseIso;
pub const text = texts.text;
const types = @import("time/date/types.zig");
pub const Date = types.Date;
pub const Months = types.Months;
pub const Range = types.Range;
pub const YearMonth = types.YearMonth;
pub const greatest = types.greatest;
