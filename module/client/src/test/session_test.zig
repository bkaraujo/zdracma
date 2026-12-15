const std = @import("std");
const wire = @import("platform/linux/wire.zig");
const sessions = @import("platform/linux/session.zig");
const compositor = @import("support/compositor.zig");

const gpa = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const id = compositor.id;

const Fixture = struct {
    memory: compositor.Memory,
    session: sessions.Session,
    server: compositor.Server,
    arena: std.heap.ArenaAllocator,

    fn init(self: *Fixture) !void {
        self.memory = .{ .gpa = gpa };
        self.session = try .init(gpa, self.memory.source(), .{ .title = "dracma", .app_id = "app" });
        self.server = .init(gpa);
        self.arena = .init(gpa);
    }

    fn deinit(self: *Fixture) void {
        self.arena.deinit();
        self.server.deinit();
        self.session.deinit();
    }

    fn requests(self: *Fixture) ![]const compositor.Sent {
        return self.server.requests(&self.session, self.arena.allocator());
    }

    fn expectPairs(self: *Fixture, expected: []const [2]u32) !void {
        const got = try compositor.pairs(self.arena.allocator(), try self.requests());
        try std.testing.expectEqualSlices([2]u32, expected, got);
    }

    /// The client asks for the registry, the compositor announces its globals, and the window is made.
    fn boot(self: *Fixture) !void {
        try self.session.start();
        try self.server.announceAll(&self.session);
        try self.server.say(&self.session, id.callback, 0, .{@as(u32, 0)});
        _ = try self.requests();
    }

    /// The compositor says how big the window is and in which state; `states` are `xdg_toplevel` states.
    fn configure(self: *Fixture, width: i32, height: i32, states: []const u32) !void {
        const array: wire.Array = .{ .bytes = std.mem.sliceAsBytes(states) };
        try self.server.say(&self.session, id.toplevel, 0, .{ width, height, array });
        try self.server.say(&self.session, id.xdg_surface, 0, .{@as(u32, 77)});
    }
};

test "the client asks for the registry and a sync, then makes the window with everything the compositor has" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.session.start();
    try f.expectPairs(&.{ .{ 1, 1 }, .{ 1, 0 } });
    try f.server.announceAll(&f.session);
    try f.server.say(&f.session, id.callback, 0, .{@as(u32, 0)});
    try f.expectPairs(&.{
        .{ id.registry, 0 }, .{ id.registry, 0 }, .{ id.registry, 0 }, .{ id.registry, 0 },
        .{ id.registry, 0 }, .{ id.registry, 0 }, .{ id.registry, 0 }, // seven binds
        .{ id.compositor, 0 }, // create_surface
        .{ id.wm_base, 2 }, // get_xdg_surface
        .{ id.xdg_surface, 1 }, // get_toplevel
        .{ id.toplevel, 2 }, .{ id.toplevel, 3 }, // title, app id
        .{ id.decoration_manager, 1 }, .{ id.decoration, 1 }, // decoration, server side
        .{ id.viewporter, 1 }, .{ id.scale_manager, 1 }, // viewport, fractional scale
        .{ id.surface, 6 }, // commit
    });
}

test "with only what xdg-shell needs, the window has no decoration, viewport nor scale object" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.session.start();
    try f.server.announce(&f.session, 1, "wl_compositor");
    try f.server.announce(&f.session, 2, "wl_shm");
    try f.server.announce(&f.session, 3, "xdg_wm_base");
    try f.server.announce(&f.session, 4, "something_else");
    _ = try f.requests();
    try f.server.say(&f.session, id.callback, 0, .{@as(u32, 0)});
    try f.expectPairs(&.{
        .{ 2, 0 },  .{ 2, 0 },  .{ 2, 0 },
        .{ 4, 0 },  .{ 6, 2 },  .{ 8, 1 },
        .{ 9, 2 },  .{ 9, 3 },  .{ 7, 6 },
    });
}

test "a window cannot be made without the compositor, the memory or the shell" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.session.start();
    try f.server.announce(&f.session, 1, "wl_compositor");
    try f.server.announce(&f.session, 2, "wl_shm");
    try equal(error.MissingGlobal, f.server.say(&f.session, id.callback, 0, .{@as(u32, 0)}));
}

test "an error of the display ends the session and says which; delete_id forgets an object" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    try f.server.say(&f.session, 1, 1, .{@as(u32, id.callback)});
    try f.server.say(&f.session, id.callback, 0, .{@as(u32, 0)});
    try equal(@as(usize, 0), (try f.requests()).len);
    try equal(error.ProtocolError, f.server.say(&f.session, 1, 0, .{ @as(u32, id.surface), @as(u32, 3), @as([]const u8, "bad") }));
    try equal(@as(?[2]u32, .{ id.surface, 3 }), f.session.failure);
}

test "messages of objects that are not known, and events that are not handled, are ignored" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    try f.server.say(&f.session, 999, 0, .{});
    try f.server.say(&f.session, id.registry, 1, .{@as(u32, 1)});
    try f.server.say(&f.session, id.compositor, 0, .{});
    try f.server.say(&f.session, id.surface, 0, .{@as(u32, 5)});
    try f.server.say(&f.session, id.toplevel, 2, .{ @as(i32, 1), @as(i32, 1) });
    try f.server.say(&f.session, id.seat, 1, .{@as([]const u8, "seat0")});
    try equal(@as(?@import("platform/event.zig").Event, null), f.session.pop());
    try equal(@as(usize, 0), (try f.requests()).len);
}

test "the compositor's ping is answered with its serial" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    try f.server.say(&f.session, id.wm_base, 0, .{@as(u32, 4242)});
    const sent = try f.requests();
    try equal(@as(usize, 1), sent.len);
    try equal(@as(u32, id.wm_base), sent[0].object);
    try equal(@as(u16, 3), sent[0].opcode);
    var args: wire.Args = .{ .data = sent[0].body };
    try equal(@as(u32, 4242), try args.uint());
}

test "a configure is acknowledged and tells the app the size in physical pixels" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    try f.configure(800, 600, &.{ 1, 4 });
    const sent = try f.requests();
    try equal(@as(u16, 4), sent[0].opcode);
    try equal(@as(u32, id.xdg_surface), sent[0].object);
    const event = f.session.pop().?.configure;
    try equal(@as(u32, 800), event.width);
    try equal(@as(u32, 600), event.height);
    try equal(@as(u16, 120), event.scale);
    try expect(event.client_decoration);
    try expect(f.session.geometry.maximized);
    try expect(f.session.geometry.active);
    try equal(@as(?@import("platform/event.zig").Event, null), f.session.pop());
}

test "a configure with no size keeps the one the window has; an unknown state is ignored" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    try f.configure(0, 0, &.{});
    try equal(@as(u32, 960), f.session.pop().?.configure.width);
    try f.configure(500, 400, &.{ 99, 3 });
    try f.configure(0, 0, &.{});
    try equal(@as(u32, 500), f.session.geometry.physical()[0]);
    try expect(!f.session.geometry.maximized);
}

test "a fullscreen window has no bar, and the bar is not drawn when the compositor draws it" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    try f.configure(800, 600, &.{});
    try equal(@as(i32, 32), f.session.content().y);
    try f.configure(800, 600, &.{2});
    try equal(@as(i32, 0), f.session.content().y);
    try f.configure(800, 600, &.{});
    try f.server.say(&f.session, id.decoration, 0, .{@as(u32, 2)});
    try equal(@as(i32, 0), f.session.content().y);
    try f.server.say(&f.session, id.decoration, 0, .{@as(u32, 1)});
    try equal(@as(i32, 32), f.session.content().y);
}

test "a configure with states that are not whole words is malformed" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    const array: wire.Array = .{ .bytes = &.{ 1, 0, 0 } };
    try equal(error.Malformed, f.server.say(&f.session, id.toplevel, 0, .{ @as(i32, 1), @as(i32, 1), array }));
}

test "the toplevel's close is an event for the app" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    try f.server.say(&f.session, id.toplevel, 1, .{});
    try equal(@as(@import("platform/event.zig").Event, .close), f.session.pop().?);
}

test "the fractional scale is told to the app, once" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    try f.server.say(&f.session, id.scale, 0, .{@as(u32, 180)});
    try equal(@as(u16, 180), f.session.pop().?.configure.scale);
    try f.server.say(&f.session, id.scale, 0, .{@as(u32, 180)});
    try f.server.say(&f.session, id.scale, 0, .{@as(u32, 0)});
    try equal(@as(?@import("platform/event.zig").Event, null), f.session.pop());
    try f.server.say(&f.session, id.surface, 2, .{@as(u32, 2)});
    try equal(@as(?@import("platform/event.zig").Event, null), f.session.pop());
}

test "without the fractional scale, the whole scale of the surface is used" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.session.start();
    try f.server.announce(&f.session, 1, "wl_compositor");
    try f.server.announce(&f.session, 2, "wl_shm");
    try f.server.announce(&f.session, 3, "xdg_wm_base");
    try f.server.say(&f.session, id.callback, 0, .{@as(u32, 0)});
    try f.server.say(&f.session, 7, 2, .{@as(u32, 2)});
    try equal(@as(u16, 240), f.session.pop().?.configure.scale);
    try f.server.say(&f.session, 7, 2, .{@as(u32, 0)});
    try equal(@as(u16, 120), f.session.pop().?.configure.scale);
}

const Event = @import("platform/event.zig").Event;

fn fixed(pixels: i32) i32 {
    return pixels * 256;
}

/// A window of 400 × 300 with a pointer, which is the 17th object.
fn withPointer(f: *Fixture) !void {
    try f.boot();
    try f.configure(400, 300, &.{4});
    try f.server.say(&f.session, id.seat, 0, .{@as(u32, 3)});
    try f.expectPairs(&.{ .{ id.xdg_surface, 4 }, .{ id.seat, 0 } });
    while (f.session.pop()) |_| {}
}

fn motion(f: *Fixture, x: i32, y: i32) !void {
    try f.server.say(&f.session, id.pointer, 2, .{ @as(u32, 1), fixed(x), fixed(y) });
}

fn click(f: *Fixture, button: u32, state: u32) !void {
    try f.server.say(&f.session, id.pointer, 3, .{ @as(u32, 50), @as(u32, 2), button, state });
}

test "a seat with a pointer gives one, once" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try withPointer(&f);
    try f.server.say(&f.session, id.seat, 0, .{@as(u32, 3)});
    try f.server.say(&f.session, id.seat, 0, .{@as(u32, 2)});
    try equal(@as(usize, 0), (try f.requests()).len);
}

test "a seat without a pointer gives none" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    try f.server.say(&f.session, id.seat, 0, .{@as(u32, 2)});
    try equal(@as(usize, 0), (try f.requests()).len);
}

test "the buttons of the bar light up when the pointer is over them, and only then is the window drawn again" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try withPointer(&f);
    try f.server.say(&f.session, id.pointer, 0, .{ @as(u32, 9), @as(u32, id.surface), fixed(100), fixed(15) });
    try equal(@as(u32, 9), f.session.serial);
    try equal(@import("platform/linux/decoration.zig").Part.title, f.session.hover);
    try equal(@as(?Event, null), f.session.pop());
    try motion(&f, 380, 15);
    try equal(@as(Event, .redraw), f.session.pop().?);
    try motion(&f, 381, 15);
    try equal(@as(?Event, null), f.session.pop());
    try f.server.say(&f.session, id.pointer, 1, .{ @as(u32, 9), @as(u32, id.surface) });
    try equal(@as(Event, .redraw), f.session.pop().?);
    try f.server.say(&f.session, id.pointer, 4, .{});
    try equal(@as(?Event, null), f.session.pop());
}

test "a click on the title moves the window, on an edge resizes it, on the buttons maximizes, minimizes or closes it" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try withPointer(&f);
    try motion(&f, 100, 15);
    try click(&f, 0x110, 1);
    try click(&f, 0x110, 0);
    try click(&f, 0x111, 1);
    try motion(&f, 100, 150);
    try click(&f, 0x110, 1);
    try motion(&f, 2, 150);
    try click(&f, 0x110, 1);
    try motion(&f, 300, 15);
    try click(&f, 0x110, 1);
    try motion(&f, 340, 15);
    try click(&f, 0x110, 1);
    try f.expectPairs(&.{ .{ id.toplevel, 5 }, .{ id.toplevel, 6 }, .{ id.toplevel, 13 }, .{ id.toplevel, 9 } });
    while (f.session.pop()) |event| try expect(event != .close);
    try motion(&f, 390, 15);
    _ = f.session.pop();
    try click(&f, 0x110, 1);
    try equal(@as(Event, .close), f.session.pop().?);
}

test "a maximized window is restored by the same button, and its edges do not resize" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try withPointer(&f);
    try f.configure(400, 300, &.{ 1, 4 });
    _ = try f.requests();
    try motion(&f, 340, 15);
    try click(&f, 0x110, 1);
    try motion(&f, 1, 150);
    try click(&f, 0x110, 1);
    try f.expectPairs(&.{.{ id.toplevel, 10 }});
}

test "with the bar drawn by the compositor, the pointer is not over any part" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try withPointer(&f);
    try f.server.say(&f.session, id.decoration, 0, .{@as(u32, 2)});
    try motion(&f, 390, 15);
    try click(&f, 0x110, 1);
    try equal(@as(usize, 0), (try f.requests()).len);
    try equal(@as(?Event, null), f.session.pop());
}

test "buffers are made for the window's size, two of them, and shown with what changed" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    try f.configure(400, 300, &.{});
    _ = try f.requests();
    const target = (try f.session.acquire()).?;
    try expect(target.fresh);
    try equal(@as(u32, 400), target.surface.width);
    try f.expectPairs(&.{ .{ id.shm, 0 }, .{ 17, 0 }, .{ 17, 0 }, .{ 17, 1 } });
    try f.session.commit(target, &.{.{ .x = 1, .y = 2, .w = 3, .h = 4 }});
    try f.expectPairs(&.{ .{ id.viewport, 2 }, .{ id.surface, 1 }, .{ id.surface, 9 }, .{ id.surface, 6 } });
    try equal(@as(u32, 1), f.memory.created);
    const second = (try f.session.acquire()).?;
    try expect(!second.fresh);
    try expect(second.slot != target.slot);
    try f.session.commit(second, &.{});
    try f.expectPairs(&.{ .{ id.surface, 1 }, .{ id.surface, 6 } });
}

test "with both buffers held, nothing is drawn, and the app is told when one is let go" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    try f.configure(400, 300, &.{});
    _ = try f.requests();
    const first = (try f.session.acquire()).?;
    try f.session.commit(first, &.{});
    const second = (try f.session.acquire()).?;
    try f.session.commit(second, &.{});
    try equal(@as(?@import("platform/linux/buffers.zig").Target, null), try f.session.acquire());
    while (f.session.pop()) |_| {}
    try f.server.say(&f.session, first.buffer, 0, .{});
    try equal(@as(Event, .redraw), f.session.pop().?);
    try f.server.say(&f.session, second.buffer, 0, .{});
    try equal(@as(?Event, null), f.session.pop());
    const again = (try f.session.acquire()).?;
    try equal(second.slot, again.slot);
}

test "a new size makes new buffers and destroys the old ones; the scale is told again" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    try f.configure(400, 300, &.{});
    const target = (try f.session.acquire()).?;
    try f.session.commit(target, &.{});
    _ = try f.requests();
    try f.configure(200, 100, &.{});
    _ = try f.requests();
    const next = (try f.session.acquire()).?;
    try expect(next.fresh);
    try equal(@as(u32, 200), next.surface.width);
    try equal(@as(u32, 1), f.memory.destroyed);
    const sent = try f.requests();
    try equal(@as(u32, target.buffer), sent[0].object);
    try equal(@as(u16, 0), sent[0].opcode);
}

test "without a viewport, the buffer's scale is the whole scale" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.session.start();
    try f.server.announce(&f.session, 1, "wl_compositor");
    try f.server.announce(&f.session, 2, "wl_shm");
    try f.server.announce(&f.session, 3, "xdg_wm_base");
    try f.server.say(&f.session, id.callback, 0, .{@as(u32, 0)});
    try f.server.say(&f.session, 7, 2, .{@as(u32, 2)});
    try f.server.say(&f.session, 8, 0, .{@as(u32, 1)});
    _ = try f.requests();
    const target = (try f.session.acquire()).?;
    try equal(@as(u32, 1920), target.surface.width);
    try f.session.commit(target, &.{});
    for (try f.requests()) |request| {
        if (request.object != 7 or request.opcode != 8) continue;
        var args: wire.Args = .{ .data = request.body };
        try equal(@as(i32, 2), try args.int());
        return;
    }
    return error.NoBufferScale;
}

test "when the memory cannot be had, the error is the window's" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.boot();
    f.memory.fail = true;
    try equal(error.ShmFailed, f.session.acquire());
}
