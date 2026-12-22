const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;

const sessions = @import("infrastructure/http/server/sessions.zig");

const bruno: [16]u8 = @splat(2);

fn session(now: i64) sessions.Session {
    return .of(bruno, .{ .login = "bruno", .name = "Bruno Araújo" }, now);
}

test "a session is found by its token until it is idle too long or closed" {
    var open: sessions.Sessions = .init(gpa, io, .{ .idle_timeout_ms = 1000 });
    defer open.deinit();

    const token = try open.open(session(0));
    try equal(sessions.token_len, token.len);
    const found = open.find(&token, 500).?;
    try equalText("bruno", found.login());
    try equalText("Bruno Araújo", found.name());
    try expect(open.find(&token, 1400) != null);
    try expect(open.find("x", 1400) == null);
    try expect(open.find(&token, 2400) == null);
    try equal(@as(usize, 0), open.count());

    const other = try open.open(session(0));
    open.close(&other);
    try expect(open.find(&other, 1) == null);
}

test "the sweep ends the sessions idle too long" {
    var open: sessions.Sessions = .init(gpa, io, .{ .idle_timeout_ms = 1000 });
    defer open.deinit();

    _ = try open.open(session(0));
    _ = try open.open(session(800));
    try equal(@as(usize, 1), open.sweep(1200));
    try equal(@as(usize, 1), open.count());
    sessions.Sessions.lookAfter(&open);
    try equal(@as(usize, 0), open.count());
    sessions.Sessions.lookAfter(&open);
}

test "wrong passwords make a login wait, doubling, until the right one" {
    var open: sessions.Sessions = .init(gpa, io, .{ .max_failures = 2 });
    defer open.deinit();

    try equal(@as(i64, 0), open.waitMs("bruno", 0));
    try open.failed("bruno", 0);
    try equal(@as(i64, 0), open.waitMs("bruno", 0));
    try open.failed("bruno", 0);
    try equal(@as(i64, 1000), open.waitMs("bruno", 0));
    try open.failed("bruno", 0);
    try equal(@as(i64, 2000), open.waitMs("bruno", 0));
    try equal(@as(i64, 0), open.waitMs("bruno", 5000));
    open.succeeded("bruno");
    open.succeeded("bruno");
    try equal(@as(i64, 0), open.waitMs("bruno", 0));

    try open.failed("ana", 0);
    _ = open.sweep(1000);
    try open.failed("ana", 1000);
    try equal(@as(i64, 1000), open.waitMs("ana", 1000));
    _ = open.sweep(1000 + 2 * sessions.max_wait_ms);
    try equal(@as(i64, 0), open.waitMs("ana", 1000));
    try open.failed("ana", 0);
}

test "the wait grows up to fifteen minutes" {
    try equal(@as(i64, 0), sessions.waitAfter(4, 5));
    try equal(@as(i64, 1000), sessions.waitAfter(5, 5));
    try equal(@as(i64, 4000), sessions.waitAfter(7, 5));
    try equal(sessions.max_wait_ms, sessions.waitAfter(40, 5));
}

test "out of memory, nothing is kept" {
    for (0..2) |fail| {
        var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = fail });
        var open: sessions.Sessions = .init(failing.allocator(), io, .{});
        defer open.deinit();
        try std.testing.expectError(error.OutOfMemory, open.failed("bruno", 0));
        try equal(@as(i64, 0), open.waitMs("bruno", 0));
    }
    var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    var open: sessions.Sessions = .init(failing.allocator(), io, .{});
    defer open.deinit();
    try std.testing.expectError(error.OutOfMemory, open.open(session(0)));
    try expect(sessions.nowMs(io) >= 0);
}

test "the administrator mode of a session: entered until a time, left, and counted" {
    var open: sessions.Sessions = .init(gpa, io, .{ .max_failures = 1 });
    defer open.deinit();
    const admin = try open.open(.of(bruno, .{ .login = "bruno", .name = "Bruno Araújo", .admin = true }, 0));
    _ = try open.open(session(0));
    try expect(open.find(&admin, 0).?.admin);
    try expect(open.elevate(&admin, 5_000));
    try equal(@as(i64, 5_000), open.find(&admin, 1).?.sudo_until_ms);
    try expect(!open.elevate("x", 5_000));
    try open.failed("ana", 0);
    try equal(sessions.Sessions.Stats{ .open = 2, .waiting = 1, .sudo = 1 }, open.stats(10));
    open.lower(&admin);
    try equal(@as(i64, 0), open.find(&admin, 1).?.sudo_until_ms);
    try equal(sessions.Sessions.Stats{ .open = 2, .waiting = 0, .sudo = 0 }, open.stats(5_000));
}
