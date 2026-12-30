const std = @import("std");
const equal = std.testing.expectEqual;
const gpa = std.testing.allocator;
const io = std.testing.io;

const time = @import("time.zig");

const hour = 3600;

/// Seconds since 1970-01-01 of a time in UTC.
fn utc(year: u16, month: u4, day: u5, hours: i64) i64 {
    var days: i64 = 0;
    for (1970..year) |each| days += std.time.epoch.getDaysInYear(@intCast(each));
    for (1..month) |each| days += std.time.epoch.getDaysInMonth(year, @enumFromInt(each));
    return (days + day - 1) * std.time.s_per_day + hours * hour;
}

fn ruled(text: []const u8, at: i64) !i32 {
    const zone: time.zone.Zone = .{ .rule = try time.zone.parseRule(text) };
    return zone.offset(at);
}

const Kind = struct { offset: i32, summer: bool = false };
const Turn = struct { at: i64, kind: u8 };

/// A TZif file of version 2, its first block empty.
fn file(out: []u8, kinds: []const Kind, turns: []const Turn, footer: []const u8) ![]const u8 {
    var writer: std.Io.Writer = .fixed(out);
    for (0..2) |block| {
        try writer.writeAll("TZif2");
        try writer.splatByteAll(0, 15);
        const counts = if (block == 0) [_]usize{ 0, 0, 0, 0, 1, 1 } else [_]usize{ 0, 0, 0, turns.len, kinds.len, 4 };
        for (counts) |count| try writer.writeInt(u32, @intCast(count), .big);
        if (block == 0) try writer.splatByteAll(0, 7);
    }
    for (turns) |turn| try writer.writeInt(i64, turn.at, .big);
    for (turns) |turn| try writer.writeByte(turn.kind);
    for (kinds) |kind| {
        try writer.writeInt(i32, kind.offset, .big);
        try writer.writeByte(@intFromBool(kind.summer));
        try writer.writeByte(0);
    }
    try writer.writeAll("LMT\x00\n");
    try writer.writeAll(footer);
    try writer.writeByte('\n');
    return writer.buffered();
}

test "a rule: the offset all year, or by the days the summer time starts and ends" {
    try equal(-3 * hour, try ruled("<-03>3", utc(2026, 12, 24, 0)));
    try equal(5 * hour + 1800, try ruled("IST-5:30", 0));
    try equal(-(hour + 62), try ruled("ABC+1:1:2", 0));
    const york = "EST5EDT,M3.2.0,M11.1.0";
    for ([_][]const u8{ york, "EST5EDT", "EST5EDT4,M3.2.0/2,M11.1.0/2:00:00" }) |text| {
        try equal(-5 * hour, try ruled(text, utc(2026, 3, 8, 7) - 1));
        try equal(-4 * hour, try ruled(text, utc(2026, 3, 8, 7)));
        try equal(-4 * hour, try ruled(text, utc(2026, 11, 1, 6) - 1));
        try equal(-5 * hour, try ruled(text, utc(2026, 11, 1, 6)));
    }
    // Over the turn of the year, in the south.
    const sydney = "AEST-10AEDT,M10.1.0,M4.1.0/3";
    try equal(11 * hour, try ruled(sydney, utc(2026, 12, 31, 20)));
    try equal(11 * hour, try ruled(sydney, utc(2027, 1, 1, 0)));
    try equal(10 * hour, try ruled(sydney, utc(2026, 7, 1, 0)));
    // December 31st is still of its year: day 360 (December 27 in 2026) had come.
    try equal(hour, try ruled("AAA0BBB,360/0,362/0", utc(2026, 12, 28, 12)));
    try equal(0, try ruled("AAA0BBB,360/0,362/0", utc(2026, 12, 31, 12)));
    // The last Sunday of a month with four of them, and of one with five.
    const lisbon = "WET0WEST,M3.5.0/1,M10.5.0";
    try equal(0, try ruled(lisbon, utc(2026, 3, 29, 1) - 1));
    try equal(hour, try ruled(lisbon, utc(2026, 3, 29, 1)));
    try equal(0, try ruled(lisbon, utc(2026, 10, 25, 1)));
    // By the day of the year: J60 is March 1st in every year, 59 is February 29 in a leap one.
    try equal(0, try ruled("AAA0BBB,J60/0,J300/0", utc(2028, 3, 1, 0) - 1));
    try equal(hour, try ruled("AAA0BBB,J60/0,J300/0", utc(2028, 3, 1, 0)));
    try equal(hour, try ruled("AAA0BBB,J60/0,J300/0", utc(2100, 3, 1, 0)));
    try equal(hour, try ruled("AAA0BBB,59/0,300/0", utc(2028, 2, 29, 0)));
    try equal(0, try ruled("AAA0BBB,59/0,300/0", utc(2028, 2, 29, 0) - 1));
    try equal(0, try ruled("AAA0BBB,J2/0,J300/0", utc(2000, 1, 1, 0)));
}

test "what is no rule is refused" {
    const wrong = [_][]const u8{
        "",               "AB3",             "<-03",             "ABC",               "ABC25",             "ABC1:60",
        "ABC1:1:x",       "ABC1D",           "ABC1DEFG:",        "ABC1DEF,",          "ABC1DEF,M3.2.0",    "ABC1DEF,M13.1.0,J1",
        "ABC1DEF,M3,J1",  "ABC1DEF,M3.2,J1", "ABC1DEF,M3.6.0,1", "ABC1DEF,M3.2.7,J1", "ABC1DEF,J0,J1",     "ABC1DEF,J1,J2,J3",
        "ABC1DEF,366,J1", "ABC1DEF,J1/x,J2", "ABC1DEF,M.1.1,J2", "ABC1DEF,M1.x.1,J2", "ABC99999999999999", "ABC1DEF99",
    };
    for (wrong) |text| try std.testing.expectError(error.Invalid, time.zone.parseRule(text));
}

test "a file: before its first change, between them, after the last by its rule or as it was" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var out: [512]u8 = undefined;
    const kinds = [_]Kind{ .{ .offset = -11188 }, .{ .offset = -3 * hour }, .{ .offset = -2 * hour, .summer = true } };
    const turns = [_]Turn{ .{ .at = -1000, .kind = 1 }, .{ .at = 1000, .kind = 2 }, .{ .at = 2000, .kind = 1 } };
    const zone = try time.zone.parse(arena.allocator(), try file(&out, &kinds, &turns, ""));
    try equal(-11188, zone.offset(-1001));
    try equal(-3 * hour, zone.offset(-1000));
    try equal(-2 * hour, zone.offset(1999));
    try equal(-3 * hour, zone.offset(2000));
    const york = try time.zone.parse(arena.allocator(), try file(&out, &kinds, &turns, "EST5EDT,M3.2.0,M11.1.0"));
    try equal(-2 * hour, york.offset(1500));
    try equal(-4 * hour, york.offset(utc(2026, 7, 1, 0)));
    const still = try time.zone.parse(arena.allocator(), try file(&out, kinds[1..2], &.{}, ""));
    try equal(-3 * hour, still.offset(0));
    try std.testing.expectError(error.Invalid, time.zone.parse(arena.allocator(), try file(&out, &kinds, &turns, "?")));
    try std.testing.expectError(error.BadHeader, time.zone.parse(arena.allocator(), &@as([60]u8, @splat('x'))));
}

test "the zone of the device: the file of the system, or what TZ says; UTC when it can't be read" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var out: [512]u8 = undefined;
    try tmp.dir.writeFile(io, .{ .sub_path = "Brasilia", .data = try file(&out, &.{.{ .offset = -3 * hour }}, &.{}, "<-03>3") });
    const folder = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}", .{&tmp.sub_path});
    const path = try std.fs.path.join(a, &.{ folder, "Brasilia" });
    try equal(-3 * hour, time.zone.load(io, a, .{ .local = path }).offset(0));
    try equal(0, time.zone.load(io, a, .{ .local = "/nowhere/localtime" }).offset(0));
    try equal(-3 * hour, time.zone.load(io, a, .{ .name = "Brasilia", .folder = folder }).offset(0));
    try equal(-3 * hour, time.zone.load(io, a, .{ .name = ":Brasilia", .folder = folder }).offset(0));
    try equal(4 * hour, time.zone.load(io, a, .{ .name = "<+04>-4", .folder = folder }).offset(0));
    try equal(0, time.zone.load(io, a, .{ .name = "", .local = path }).offset(0));
    try equal(0, time.zone.load(io, a, .{ .name = "Nowhere/At_All" }).offset(0));
    try equal(0, time.zone.load(io, std.testing.failing_allocator, .{ .name = "Brasilia" }).offset(0));
}
