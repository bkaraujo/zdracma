//! The text of a line: messages formatted into a buffer of a fixed size, and the time they start with, local with libc and in
//! UTC without it.
const std = @import("std");
const with_libc = @import("builtin").link_libc;

const types = @import("logger/core/types.zig");

/// 9999-12-31 23:59:59: the last moment the line has four digits for.
const last_utc_second = 253_402_300_799;

/// Local time needs the C library; without it the line carries UTC.
const libc_time = if (with_libc) struct {
    extern "c" fn localtime_r(seconds: *const i64, out: *types.Tm) ?*types.Tm;
} else struct {};

/// Formats into `buffer` as a NUL-terminated string; what does not fit is cut.
pub fn render(buffer: []u8, comptime format: []const u8, args: anytype) [:0]const u8 {
    const body = buffer[0 .. buffer.len - 1];
    const written = std.fmt.bufPrint(body, format, args) catch body;
    buffer[written.len] = 0;
    return buffer[0..written.len :0];
}

/// The time now, as `formatMoment` writes it.
pub fn timestamp(out: *[types.timestamp_length]u8) []const u8 {
    const now = std.Io.Clock.real.now(std.Io.Threaded.global_single_threaded.io());
    const seconds: i64 = @intCast(@divFloor(now.nanoseconds, std.time.ns_per_s));
    const micros: u32 = @intCast(@divFloor(@mod(now.nanoseconds, std.time.ns_per_s), std.time.ns_per_us));
    return formatMoment(seconds, micros, out);
}

/// `seconds` since the epoch as `YYYY-MM-DD HH:MM:SS.uuuuuu` in local time; empty when the time cannot be represented.
pub fn formatMoment(seconds: i64, micros: u32, out: *[types.timestamp_length]u8) []const u8 {
    if (with_libc) return formatLocal(seconds, micros, out);
    return formatUtc(seconds, micros, out);
}

fn formatLocal(seconds: i64, micros: u32, out: *[types.timestamp_length]u8) []const u8 {
    var parts: types.Tm = undefined;
    const moment = libc_time.localtime_r(&seconds, &parts) orelse return "";
    return write(out, @bitCast(1900 + moment.year), @bitCast(moment.mon + 1), .{
        @bitCast(moment.mday), @bitCast(moment.hour), @bitCast(moment.min), @bitCast(moment.sec),
    }, micros);
}

/// The same line from the epoch, without time zones.
pub fn formatUtc(seconds: i64, micros: u32, out: *[types.timestamp_length]u8) []const u8 {
    if (seconds < 0 or seconds > last_utc_second) return "";
    const second: u64 = @intCast(seconds);
    const day = std.time.epoch.EpochSeconds{ .secs = second };
    const date = day.getEpochDay().calculateYearDay();
    const month = date.calculateMonthDay();
    const clock = day.getDaySeconds();
    return write(out, date.year, @backingInt(month.month), .{
        month.day_index + 1, clock.getHoursIntoDay(), clock.getMinutesIntoHour(), clock.getSecondsIntoMinute(),
    }, micros);
}

fn write(out: *[types.timestamp_length]u8, year: u32, month: u32, rest: [4]u32, micros: u32) []const u8 {
    return std.fmt.bufPrint(out, "{d:0>4}-{d:0>2}-{d:0>2} {d:0>2}:{d:0>2}:{d:0>2}.{d:0>6}", .{
        year, month, rest[0], rest[1], rest[2], rest[3], micros,
    }) catch "";
}
