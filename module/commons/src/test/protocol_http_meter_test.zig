const std = @import("std");
const equal = std.testing.expectEqual;

const message = @import("protocol/http/message.zig");
const meters = @import("protocol/http/meter.zig");
const Meter = meters.Meter;

const minute = 60_000;

test "each request counts in its minute, by the class of its status and the range of its time" {
    var meter: Meter = .{};
    const start = 10 * minute;
    meter.record(start + 1, 200, 400);
    meter.record(start + 2, 204, 1_500);
    meter.record(start + 3, 404, 3_000);
    meter.record(start + 4, 503, 20_000_000);
    meter.record(start + 5, 99, 400);
    meter.record(start + 6, 700, 400);
    const report = meter.report(start + 30_000);
    const now = report.minutes[meters.window - 1];
    try equal(start, now.start_ms);
    try equal(@as(u32, 6), now.total);
    try equal([5]u32{ 1, 2, 0, 1, 2 }, now.classes);
    try equal(@as(?u32, 500), now.p50_us);
    try equal(@as(?u32, null), now.p95_us);
    try equal(@as(u32, 6), report.total);
    for (report.minutes[0 .. meters.window - 1]) |before| {
        try equal(@as(u32, 0), before.total);
        try equal(@as(?u32, null), before.p50_us);
    }
}

test "the report covers the minute running and the four before; older minutes and late records do not count" {
    var meter: Meter = .{};
    for (0..7) |index| {
        const at = @as(i64, @intCast(index)) * minute;
        for (0..index + 1) |_| meter.record(at, 200, 1_000);
    }
    // Recorded late: its slot already holds a later minute.
    meter.record(0, 200, 1_000);
    const report = meter.report(6 * minute + 1);
    try equal(@as(i64, 2 * minute), report.minutes[0].start_ms);
    for (report.minutes, 3..) |shown, expected| try equal(@as(u32, @intCast(expected)), shown.total);
    try equal(@as(u32, 3 + 4 + 5 + 6 + 7), report.total);
    try equal(@as(?u32, 1_000), report.p99_us);
}

test "a slot whose minute moved on is zeroed by the next record, also after a lost race" {
    const atomics = @import("concurrency/atomics.zig");
    var meter: Meter = .{};
    meter.record(0, 200, 100);
    atomics.forced_failures.store(1, .monotonic);
    meter.record(6 * minute, 500, 100);
    const report = meter.report(6 * minute);
    try equal([5]u32{ 0, 0, 0, 0, 1 }, report.minutes[meters.window - 1].classes);
}

test "the shares: the bound of the range where the share of the requests falls" {
    var times: [meters.ranges]u32 = @splat(0);
    try equal(@as(?u32, null), meters.share(times, 50));
    times[0] = 90;
    times[5] = 9;
    times[meters.ranges - 1] = 1;
    try equal(@as(?u32, 500), meters.share(times, 50));
    try equal(@as(?u32, 20_000), meters.share(times, 95));
    try equal(@as(?u32, 20_000), meters.share(times, 99));
    try equal(@as(?u32, null), meters.share(times, 100));
    try equal(@as(usize, 0), meters.rangeOf(0));
    try equal(@as(usize, meters.bounds_us.len), meters.rangeOf(10_000_001));
}

var now_us: i64 = 0;

fn fakeClock() i64 {
    now_us += 2_000;
    return now_us;
}

fn answer(_: ?*anyopaque, _: std.mem.Allocator, _: *message.Request) anyerror!message.Response {
    return message.Response.init(.created, "");
}

fn fail(_: ?*anyopaque, _: std.mem.Allocator, _: *message.Request) anyerror!message.Response {
    return error.Broken;
}

test "the filter measures what comes after it, and counts a failure as a 500" {
    var meter: Meter = .{ .clock = fakeClock };
    now_us = 5 * minute * 1000;

    const server = @import("protocol/http/server.zig");
    const filters = [_]server.Filter{meter.filter()};
    var request: message.Request = .{ .method = .get, .path = "/" };
    const next: server.Next = .{ .filters = &filters, .handler = .{ .call = answer } };
    const response = try next.run(std.testing.allocator, &request);
    try equal(message.Response.init(.created, "").status, response.status);
    const failing: server.Next = .{ .filters = &filters, .handler = .{ .call = fail } };
    try std.testing.expectError(error.Broken, failing.run(std.testing.allocator, &request));
    const report = meter.report(@divFloor(now_us, 1000));
    try equal([5]u32{ 0, 1, 0, 0, 1 }, report.minutes[meters.window - 1].classes);
    try equal(@as(?u32, 2_000), report.p50_us);
}
