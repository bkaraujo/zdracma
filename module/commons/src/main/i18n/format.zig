//! Numbers, money and dates as each language writes them.
//!
//! The interface of `i18n/format/`, whose files are private; the rest of the code reaches it as `format` of `i18n.zig`.
const formats = @import("i18n/format/format.zig");
pub const amount = formats.amount;
pub const date = formats.date;
pub const dayMonth = formats.dayMonth;
pub const integer = formats.integer;
pub const money = formats.money;
pub const yearMonth = formats.yearMonth;
const types = @import("i18n/format/types.zig");
pub const Date = types.Date;
