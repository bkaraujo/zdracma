//! Civil dates and months, without time zone. Years from 1 to 9999.
//!
//! The interface of `shared/date/`, read as `shared.date`.
const calendar = @import("domain/shared/date/calendar.zig");
pub const addMonths = calendar.addMonths;
pub const daysIn = calendar.daysIn;
pub const first = calendar.first;
pub const fromSerial = calendar.fromSerial;
pub const last = calendar.last;
pub const monthOf = calendar.monthOf;
pub const order = calendar.order;
pub const plus = calendar.plus;
pub const serial = calendar.serial;
pub const toI18n = calendar.toI18n;
pub const until = calendar.until;
pub const valid = calendar.valid;
const types = @import("domain/shared/date/types.zig");
pub const Date = types.Date;
pub const YearMonth = types.YearMonth;
pub const greatest = types.greatest;
