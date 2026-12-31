//! Values of the domain as the server writes them in text: a `date` as `2026-12-17`, a `numeric(12, 2)` as `-12.30`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;

/// A cell whose text is not of the type asked of it.
pub const Error = error{BadRow};

/// `2026-12-17`; a day that is not of the calendar is a bad row.
pub fn day(text: []const u8) Error!date.Date {
    return date.parseIso(text) orelse error.BadRow;
}

/// A day already kept. One past the year 9999, which the rules refuse now but was once written, is read as the last day
/// there is, so that the ledger can still be read.
pub fn keptDay(text: []const u8) Error!date.Date {
    const year = text[0 .. std.mem.indexOfScalar(u8, text, '-') orelse text.len];
    if (year.len <= 4) return day(text);
    _ = try digits(u32, year);
    return date.greatest;
}

/// The month closed of a ledger, from its last day.
pub fn monthClosed(text: []const u8) Error!date.YearMonth {
    return date.monthOf(try keptDay(text));
}

pub const dayText = date.iso;

/// The cents of `-12.3`, `12.30` or `12`; more than two places, or anything else, is a bad row.
pub fn cents(text: []const u8) Error!i64 {
    const negative = std.mem.startsWith(u8, text, "-");
    const unsigned = text[@intFromBool(negative)..];
    const point = std.mem.indexOfScalar(u8, unsigned, '.') orelse unsigned.len;
    const fraction = if (point < unsigned.len) unsigned[point + 1 ..] else "";
    if (point == 0 or fraction.len > 2) return error.BadRow;
    var value = try digits(i64, unsigned[0..point]) * 100;
    if (fraction.len > 0) value += @as(i64, try digit(fraction[0])) * 10;
    if (fraction.len > 1) value += try digit(fraction[1]);
    return if (negative) -value else value;
}

/// `-12.30`.
pub fn centsText(arena: Allocator, value: i64) Allocator.Error![]const u8 {
    const sign: []const u8 = if (value < 0) "-" else "";
    const size = @abs(value);
    return std.fmt.allocPrint(arena, "{s}{d}.{d:0>2}", .{ sign, size / 100, size % 100 });
}

/// A whole number of a `numeric` column (the server writes `5`, or `5.0`).
pub fn whole(comptime T: type, text: []const u8) Error!T {
    return digits(T, text[0 .. std.mem.indexOfScalar(u8, text, '.') orelse text.len]);
}

fn digits(comptime T: type, text: []const u8) Error!T {
    if (text.len == 0) return error.BadRow;
    var value: T = 0;
    for (text) |each| value = std.math.add(T, std.math.mul(T, value, 10) catch return error.BadRow, try digit(each)) catch return error.BadRow;
    return value;
}

fn digit(char: u8) Error!u8 {
    return if (std.ascii.isDigit(char)) char - '0' else error.BadRow;
}
