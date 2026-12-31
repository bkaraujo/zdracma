const std = @import("std");
const equal = std.testing.expectEqual;

/// What `now` answers, in seconds since 1970-01-01.
var clock: i64 = 0;

fn now(_: ?*anyopaque, _: std.Io.Clock) std.Io.Timestamp {
    return .{ .nanoseconds = @as(i96, clock) * std.time.ns_per_s };
}

test "today is the day of the device, not of UTC" {
    var vtable = std.testing.io.vtable.*;
    vtable.now = now;
    const io: std.Io = .{ .userdata = std.testing.io.userdata, .vtable = &vtable };

    const time = @import("time.zig");
    const date = time.date;
    const calendar: time.calendar.Calendar = .{ .io = io, .zone = .{ .rule = try time.zone.parseRule("<-03>3") } };
    const christmas: date.Date = .{ .year = 2026, .month = 12, .day = 25 };
    // 2026-12-25 02:30 in UTC, still the 24th in Brasília.
    clock = @as(i64, date.serial(christmas)) * std.time.s_per_day + 9000;
    try equal(date.Date{ .year = 2026, .month = 12, .day = 24 }, calendar.today());
    try equal(@as(i64, 1800 * 1000), calendar.left());
    clock += 1800;
    try equal(christmas, calendar.today());
    try equal(@as(i64, std.time.ms_per_day), calendar.left());
    try equal(christmas, (time.calendar.Calendar{ .io = io }).today());
}
