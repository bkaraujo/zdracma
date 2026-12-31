//! Numbers, money and dates as each language writes them: the patterns, separators, currency symbol and month names
//! are the `format.*` keys of the message file.
const std = @import("std");
const Writer = std.Io.Writer;

const term = @import("i18n/message/entries.zig").term;
const fill = @import("i18n/message/template.zig").fill;
const Money = @import("money.zig").Money;
const days = @import("time.zig").date;

/// The keys `<prefix>1` to `<prefix>12`.
pub fn numbered(comptime prefix: []const u8) [12][]const u8 {
    var result: [12][]const u8 = undefined;
    for (&result, 1..) |*key, month| key.* = prefix ++ std.fmt.comptimePrint("{d}", .{month});
    return result;
}

/// `1.234` / `1,234`.
pub fn integer(w: *Writer, file: []const u8, value: i64) Writer.Error!void {
    if (value < 0) try w.writeByte('-');
    try grouped(w, @abs(value), term(file, "format.number.thousands"));
}

/// `R$ 1.234,56` / `R$1,234.56`.
pub fn money(w: *Writer, file: []const u8, value: Money) Writer.Error!void {
    const cents = value.cents;
    if (cents < 0) try w.writeByte('-');
    try fill(w, file, term(file, "format.money"), &.{
        .{ .name = "symbol", .value = .{ .text = term(file, "format.currency.symbol") } },
        .{ .name = "amount", .value = .{ .amount = @abs(cents) } },
    });
}

/// The units and cents of an amount, without symbol: `1.234,56`.
pub fn amount(w: *Writer, file: []const u8, cents: u64) Writer.Error!void {
    try grouped(w, cents / 100, term(file, "format.number.thousands"));
    try w.print("{s}{d:0>2}", .{ term(file, "format.number.decimal"), cents % 100 });
}

/// `30/09/2026` / `9/30/2026`.
pub fn date(w: *Writer, file: []const u8, value: days.Date) Writer.Error!void {
    try pattern(w, file, "format.date", value);
}

/// `setembro de 2026` / `September 2026`.
pub fn yearMonth(w: *Writer, file: []const u8, value: days.YearMonth) Writer.Error!void {
    try pattern(w, file, "format.year_month", days.first(value));
}

/// `30 de set.` / `Sep 30`.
pub fn dayMonth(w: *Writer, file: []const u8, value: days.Date) Writer.Error!void {
    try pattern(w, file, "format.day_month", value);
}

/// `{day}` and `{month}` as they are, `{dd}` and `{mm}` with two digits, `{month_name}`, `{month_short}`, `{year}`.
fn pattern(w: *Writer, file: []const u8, key: []const u8, value: days.Date) Writer.Error!void {
    const types = @import("i18n/format/types.zig");
    try fill(w, file, term(file, key), &.{
        .{ .name = "day", .value = .{ .plain = value.day } },
        .{ .name = "dd", .value = .{ .code = value.day } },
        .{ .name = "month", .value = .{ .plain = value.month } },
        .{ .name = "mm", .value = .{ .code = value.month } },
        .{ .name = "month_name", .value = .{ .text = term(file, types.month_names[value.month - 1]) } },
        .{ .name = "month_short", .value = .{ .text = term(file, types.month_shorts[value.month - 1]) } },
        .{ .name = "year", .value = .{ .plain = value.year } },
    });
}

fn grouped(w: *Writer, value: u64, separator: []const u8) Writer.Error!void {
    if (value < 1000) return w.print("{d}", .{value});
    try grouped(w, value / 1000, separator);
    try w.print("{s}{d:0>3}", .{ separator, value % 1000 });
}
