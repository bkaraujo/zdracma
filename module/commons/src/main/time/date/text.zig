//! Writes days and reads them: `15/12/2026`, as Brazil writes them, and `2026-12-15` (ISO 8601). The other languages are of
//! `i18n.format`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Date = @import("time/date/types.zig").Date;

/// `15/12/2026`.
pub fn text(a: Allocator, d: Date) Allocator.Error![]const u8 {
    return std.fmt.allocPrint(a, "{d:0>2}/{d:0>2}/{d:0>4}", .{ d.day, d.month, d.year });
}

/// `2026-12-15`.
pub fn iso(a: Allocator, d: Date) Allocator.Error![]const u8 {
    return std.fmt.allocPrint(a, "{d:0>4}-{d:0>2}-{d:0>2}", .{ d.year, d.month, d.day });
}

/// `d/m/aaaa` as typed: one or two digits for the day and the month, four for the year, from 1000 on; null when it is not
/// a real date.
pub fn parse(typed: []const u8) ?Date {
    var parts = std.mem.splitScalar(u8, std.mem.trim(u8, typed, " "), '/');
    const day = number(parts.next(), 2) orelse return null;
    const month = number(parts.next(), 2) orelse return null;
    const year = number(parts.next(), 4) orelse return null;
    if (parts.next() != null or year < 1000) return null;
    return real(year, month, day);
}

/// `2026-12-15`, every digit there; null when it is not a real date.
pub fn parseIso(written: []const u8) ?Date {
    if (written.len != 10 or written[4] != '-' or written[7] != '-') return null;
    const year = number(written[0..4], 4) orelse return null;
    const month = number(written[5..7], 2) orelse return null;
    const day = number(written[8..10], 2) orelse return null;
    return real(year, month, day);
}

/// `month` and `day` are of two digits.
fn real(year: u16, month: u16, day: u16) ?Date {
    const found: Date = .{ .year = year, .month = @intCast(month), .day = @intCast(day) };

    const calendar = @import("time/date/calendar.zig");
    return if (calendar.valid(found)) found else null;
}

/// Digits only, from one to `most` of them, which are four at most.
fn number(part: ?[]const u8, most: usize) ?u16 {
    const digits = part orelse return null;
    if (digits.len == 0 or digits.len > most) return null;
    var value: u16 = 0;
    for (digits) |char| {
        if (!std.ascii.isDigit(char)) return null;
        value = value * 10 + (char - '0');
    }
    return value;
}
