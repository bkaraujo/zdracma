const std = @import("std");
const equal = std.testing.expectEqual;
const equalSlices = std.testing.expectEqualSlices;

const randr = @import("infrastructure/ui/platform/x11/randr.zig");
const xserver = @import("support/xserver.zig");
const Fixture = xserver.Fixture;
const Monitor = xserver.Monitor;
const get16 = xserver.get16;
const op = xserver.op;

/// Where `CreateWindow` put the window and how big: x, y, width, height.
fn created(f: *Fixture) ![4]u16 {
    for (try f.requests()) |sent| {
        if (sent.opcode != op(.create_window)) continue;
        return .{ get16(sent.bytes, 12), get16(sent.bytes, 14), get16(sent.bytes, 16), get16(sent.bytes, 18) };
    }
    return error.NoWindow;
}

/// The session up to the window, with RandR answering as `answers` says.
fn boot(f: *Fixture) ![4]u16 {
    try f.session.start();
    f.clear();
    try f.setUp();
    try f.answer();
    return created(f);
}

test "with RandR 1.5 the window opens in the middle of the primary monitor, sized by it" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    f.answers.randr = true;
    f.answers.monitors = &.{
        .{ .width = 1920, .height = 1080, .outputs = 2 },
        .{ .x = 1920, .width = 2560, .height = 1440, .primary = true },
    };
    try equal([4]u16{ 2240, 180, 1920, 1080 }, try boot(&f));
    try equal([2]u32{ 1920, 1080 }, f.session.size());
}

test "with no primary monitor, the first; a monitor above or left of the screen's origin is placed there" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    f.answers.randr = true;
    f.answers.monitors = &.{
        .{ .x = -1366, .y = -768, .width = 1366, .height = 768 },
        .{ .width = 1920, .height = 1080 },
    };
    const window = try boot(&f);
    try equal(@as(i16, -1025), @as(i16, @bitCast(window[0])));
    try equal(@as(i16, -576), @as(i16, @bitCast(window[1])));
    try equalSlices(u16, &.{ 683, 384 }, window[2..]);
}

/// Answers what the session waits for until `kind` is next, then forgets the requests sent.
fn until(f: *Fixture, kind: std.meta.Tag(@import("infrastructure/ui/platform/x11/session.zig").Kind)) !void {
    while (f.session.pending.items[0].kind != kind) try f.answerFirst();
    f.clear();
}

test "RandR is asked its version, then its monitors, under its own opcode" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    f.answers.randr = true;
    f.answers.monitors = &.{.{ .width = 1366, .height = 768 }};
    try f.session.start();
    f.clear();
    try f.setUp();
    try until(&f, .randr);
    try f.answerFirst();
    const version = (try f.requests())[0];
    try equalSlices(u8, &.{ xserver.randr_major, randr.query_version }, version.bytes[0..2]);
    try equalSlices(u32, &randr.version, &.{ xserver.get32(version.bytes, 4), xserver.get32(version.bytes, 8) });
    try until(&f, .randr_version);
    try f.answerFirst();
    const monitors = (try f.requests())[0];
    try equalSlices(u8, &.{ xserver.randr_major, randr.get_monitors }, monitors.bytes[0..2]);
    try equalSlices(u32, &.{ xserver.root, 1 }, &.{ xserver.get32(monitors.bytes, 4), xserver.get32(monitors.bytes, 8) });
    try f.answer();
    try equal([4]u16{ 341, 192, 683, 384 }, try created(&f));
}

test "without RandR 1.5, or with no monitor listed, the whole screen is the monitor" {
    const cases = [_]struct { randr: bool, version: [2]u32, monitors: []const Monitor }{
        .{ .randr = false, .version = .{ 1, 5 }, .monitors = &.{} },
        .{ .randr = true, .version = .{ 1, 4 }, .monitors = &.{} },
        .{ .randr = true, .version = .{ 0, 9 }, .monitors = &.{} },
        .{ .randr = true, .version = .{ 1, 6 }, .monitors = &.{} },
        .{ .randr = true, .version = .{ 2, 0 }, .monitors = &.{} },
    };
    for (cases) |case| {
        var f: Fixture = undefined;
        f.init();
        defer f.deinit();
        f.answers.randr = case.randr;
        f.answers.randr_version = case.version;
        f.answers.monitors = case.monitors;
        try equal([4]u16{ 480, 270, 960, 540 }, try boot(&f));
    }
}

test "an error of RandR does not end the session: the window opens on the whole screen" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    f.answers.randr = true;
    try f.session.start();
    f.clear();
    try f.setUp();
    try until(&f, .monitors);
    const sequence = f.session.pending.items[0].sequence;
    try f.feed(&xserver.failure(1, sequence, xserver.randr_major));
    try f.answer();
    try equal([4]u16{ 480, 270, 960, 540 }, try created(&f));
    try equal(@as(?[2]u8, null), f.session.failure);
}

test "a list of monitors cut short keeps the monitors that came whole" {
    const a = std.testing.allocator;
    const list = try xserver.monitorList(a, &.{ .{ .width = 1280, .height = 1024 }, .{ .x = 1280, .width = 1920, .height = 1080, .primary = true } });
    defer a.free(list);
    var bytes: [32 + 28 + 10]u8 = @splat(0);
    xserver.put32(&bytes, 12, 2);
    @memcpy(bytes[32..], list[0 .. bytes.len - 32]);
    try equal(@as(?@import("infrastructure/ui/platform/placement.zig").Rect, .{ .width = 1280, .height = 1024 }), randr.pick(&bytes));
    const none: [32]u8 = @splat(0);
    try equal(@as(?@import("infrastructure/ui/platform/placement.zig").Rect, null), randr.pick(&none));
}

test "the hints say the window's place and size are the program's and the user's" {
    const hints = randr.normalHints(.{ .x = -10, .y = 20, .width = 300, .height = 200 });
    try equalSlices(u32, &.{ 0xf, @bitCast(@as(i32, -10)), 20, 300, 200, 0 }, hints[0..6]);
}
