//! The day of the device: its time zone, and the turn of the day with the app open.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const date = @import("domain/shared.zig").date;
const calendars = @import("infrastructure/ui/shell/calendar.zig");

/// What `now` answers, in seconds since 1970-01-01.
var clock: i64 = 0;

fn now(_: ?*anyopaque, _: std.Io.Clock) std.Io.Timestamp {
    return .{ .nanoseconds = @as(i96, clock) * std.time.ns_per_s };
}

/// The clock of the tests, in the time zone `rule`.
fn calendarOf(vtable: *std.Io.VTable, rule: []const u8) !calendars.Calendar {
    vtable.* = std.testing.io.vtable.*;
    vtable.now = now;

    const time = @import("commons/time.zig");
    return .{ .io = .{ .userdata = std.testing.io.userdata, .vtable = vtable }, .zone = .{ .rule = try time.zone.parseRule(rule) } };
}

const christmas: date.Date = .{ .year = 2026, .month = 12, .day = 25 };
/// 2026-12-25 02:30 in UTC, still the 24th in Brasília.
const night = @as(i64, 20_812) * std.time.s_per_day + 9000;

test "today is the day of the device, not of UTC" {
    var vtable: std.Io.VTable = undefined;
    const calendar = try calendarOf(&vtable, "<-03>3");
    try equal(20_812, date.serial(christmas));
    clock = night;
    try equal(date.Date{ .year = 2026, .month = 12, .day = 24 }, calendar.today());
    try equal(@as(i64, 1800 * 1000), calendar.left());
    clock += 1800;
    try equal(christmas, calendar.today());
    try equal(@as(i64, std.time.ms_per_day), calendar.left());
    try equal(christmas, (calendars.Calendar{ .io = calendar.io }).today());
}

test "the day turns with the app open, which wakes for it, and Lançar opens on the new day" {
    const desks = @import("support/desk.zig");
    const Desk = desks.Desk;
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    const application = &desk.application;
    // Without the clock, nothing asks for a frame.
    try desk.draw();
    try equal(@as(?i64, null), application.app().wake());
    var vtable: std.Io.VTable = undefined;
    clock = night;
    application.calendar = try calendarOf(&vtable, "<-03>3");
    application.start(application.calendar.?.today());
    // Before the first frame nothing asks for one: a frame before the window is configured is a protocol error.
    application.turns = 0;
    try equal(@as(?i64, null), application.app().wake());
    try desk.example(.statement);
    try equal(@as(u8, 24), application.today.day);
    try equal(@as(?i64, desk.now + 1800 * 1000), application.app().wake());
    // It slept: the day turned before the time of the frames got there.
    clock += 1801;
    try equal(@as(?i64, desk.now), application.app().wake());
    try desk.wait(1000);
    try equal(christmas, application.today);
    try desk.click(desks.tools.child("action"));
    try std.testing.expectEqualStrings("25/12/2026", application.screens.statement.entry.day.slice());

    const shells = @import("infrastructure/ui/shell/shell.zig");
    try equal(shells.Screen.statement, application.shell.screen);
}
