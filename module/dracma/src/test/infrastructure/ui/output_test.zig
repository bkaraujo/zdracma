const std = @import("std");
const equal = std.testing.expectEqual;

const protocol = @import("infrastructure/ui/platform/linux/protocol.zig");
const compositor = @import("support/compositor.zig");
const id = compositor.id;
const fixtures = @import("support/fixture.zig");
const Fixture = fixtures.Fixture;

const op = struct {
    const geometry = @backingInt(protocol.Output.geometry);
    const mode = @backingInt(protocol.Output.mode);
    const done = @backingInt(protocol.Output.done);
    const scale = @backingInt(protocol.Output.scale);
};

/// The monitor's mode (flags, pixels, refresh in mHz).
fn mode(f: *Fixture, flags: u32, width: i32, height: i32) !void {
    try f.server.say(&f.session, id.output, op.mode, .{ flags, width, height, @as(i32, 60000) });
}

fn scale(f: *Fixture, factor: i32) !void {
    try f.server.say(&f.session, id.output, op.scale, .{factor});
}

fn done(f: *Fixture) !void {
    try f.server.say(&f.session, id.output, op.done, .{});
}

fn size(f: *const Fixture) [2]i32 {
    return .{ f.session.geometry.width, f.session.geometry.height };
}

test "the window starts at the size the monitor's mode in use gives it; other modes and the geometry are ignored" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    try f.server.say(&f.session, id.output, op.geometry, .{ @as(i32, 0), @as(i32, 0), @as(i32, 600), @as(i32, 340) });
    try mode(&f, 0, 1280, 720);
    try mode(&f, protocol.output_mode_current | 2, 2560, 1440);
    try done(&f);
    try equal([2]i32{ 1920, 1080 }, size(&f));
    try f.configure(0, 0, &.{});
    try equal(@as(u32, 1920), f.session.pop().?.configure.width);
}

test "a monitor of scale 2 halves the window in logical pixels; a scale under 1 counts as 1" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    try mode(&f, protocol.output_mode_current, 3840, 2160);
    try scale(&f, 2);
    try done(&f);
    try equal([2]i32{ 960, 540 }, size(&f));
    var g: Fixture = undefined;
    try g.init();
    defer g.deinit();
    try g.boot();
    try mode(&g, protocol.output_mode_current, 1920, 1080);
    try scale(&g, 0);
    try done(&g);
    try equal([2]i32{ 960, 540 }, size(&g));
}

test "the monitor sizes the window once, and only before the compositor did; with no mode it keeps its size" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    try done(&f);
    try mode(&f, protocol.output_mode_current, 1920, 0);
    try done(&f);
    try mode(&f, protocol.output_mode_current, -5, 1080);
    try done(&f);
    try equal([2]i32{ 960, 640 }, size(&f));
    try mode(&f, protocol.output_mode_current, 1366, 768);
    try done(&f);
    try equal([2]i32{ 683, 384 }, size(&f));
    try mode(&f, protocol.output_mode_current, 3840, 2160);
    try done(&f);
    try equal([2]i32{ 683, 384 }, size(&f));
    var g: Fixture = undefined;
    try g.init();
    defer g.deinit();
    try g.boot();
    try g.configure(800, 600, &.{});
    try mode(&g, protocol.output_mode_current, 1366, 768);
    try done(&g);
    try equal([2]i32{ 800, 600 }, size(&g));
}

test "with two monitors, the first one announced is the one bound" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.session.start();
    try f.server.announceAll(&f.session);
    try f.server.announce(&f.session, 20, "wl_output");
    _ = try f.requests();
    try f.server.say(&f.session, id.callback, 0, .{@as(u32, 0)});
    const sent = try f.requests();

    const wire = @import("infrastructure/ui/platform/linux/wire.zig");
    var args: wire.Args = .{ .data = sent[8].body };
    try equal(@as(u32, 9), try args.uint());
    try std.testing.expectEqualStrings("wl_output", try args.string());
    try equal(@as(u32, 2), try args.uint());
    try equal(@as(u32, id.output), try args.uint());
}
