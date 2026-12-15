const std = @import("std");
const wire = @import("platform/linux/wayland/connection.zig");
const p = @import("platform/linux/wayland/protocol.zig");
const windows = @import("platform/linux/wayland/window.zig");
const decoration = @import("platform/decoration.zig");
const fake = @import("support/compositor.zig");

const testing = std.testing;
const Window = windows.Window;
const Compositor = fake.Compositor;
const s = []const u8;

// The ids the window gives, in the order of `announce`.
const registry = 2;
const compositor_id = 4;
const shm_id = 5;
const wm_base = 6;
const seat = 7;
const output = 8;
const surface = 9;
const xdg_surface = 10;
const toplevel = 11;
const pointer = 12;

/// The globals of a compositor like GNOME's: newer versions than the window binds.
fn announce(c: *Compositor) !void {
    try c.event(registry, p.registry.global, .{ @as(u32, 1), @as(s, "wl_compositor"), @as(u32, 6) });
    try c.event(registry, p.registry.global, .{ @as(u32, 2), @as(s, "wl_shm"), @as(u32, 2) });
    try c.event(registry, p.registry.global, .{ @as(u32, 3), @as(s, "xdg_wm_base"), @as(u32, 6) });
    try c.event(registry, p.registry.global, .{ @as(u32, 4), @as(s, "wl_seat"), @as(u32, 9) });
    try c.event(registry, p.registry.global, .{ @as(u32, 5), @as(s, "wl_output"), @as(u32, 4) });
    try c.event(registry, p.registry.global, .{ @as(u32, 6), @as(s, "wp_viewporter"), @as(u32, 1) });
    try c.event(3, p.callback.done, .{@as(u32, 0)});
    try c.flush();
}

const Opened = struct { window: Window, compositor: Compositor };

/// A window shown at its default size, the requests up to there already read.
fn opened() !Opened {
    const both = try fake.pair("Título");
    var result: Opened = .{ .window = both[0], .compositor = both[1] };
    errdefer result.window.close();
    errdefer result.compositor.close();
    try announce(&result.compositor);
    try result.window.bindGlobals();
    try result.compositor.event(toplevel, p.toplevel.configure, .{ @as(i32, 0), @as(i32, 0), wire.Array{ .bytes = "" } });
    try result.compositor.event(xdg_surface, p.xdg_surface.configure, .{@as(u32, 1)});
    try result.compositor.flush();
    try result.window.show();
    for (0..15) |_| _ = try result.compositor.any();
    try testing.expect(try result.compositor.quiet());
    return result;
}

fn done(o: *Opened) void {
    o.window.close();
    o.compositor.close();
}

test "the window binds the globals it needs, at the versions it knows, and shows a titled toplevel" {
    const both = try fake.pair("Título");
    var window = both[0];
    var c = both[1];
    defer window.close();
    defer c.close();
    try announce(&c);
    try window.bindGlobals();
    _ = try c.expect(p.display_id, p.display.get_registry);
    _ = try c.expect(p.display_id, p.display.sync);
    const binds = [_]struct { name: u32, interface: s, version: u32, id: u32 }{
        .{ .name = 1, .interface = "wl_compositor", .version = 6, .id = compositor_id },
        .{ .name = 2, .interface = "wl_shm", .version = 1, .id = shm_id },
        .{ .name = 3, .interface = "xdg_wm_base", .version = 1, .id = wm_base },
        .{ .name = 4, .interface = "wl_seat", .version = 1, .id = seat },
        .{ .name = 5, .interface = "wl_output", .version = 2, .id = output },
    };
    for (binds) |bind| {
        var args = try c.expect(registry, p.registry.bind);
        try testing.expectEqual(bind.name, try args.uint());
        try testing.expectEqualStrings(bind.interface, try args.string());
        try testing.expectEqual(bind.version, try args.uint());
        try testing.expectEqual(bind.id, try args.uint());
    }
    try c.event(toplevel, p.toplevel.configure, .{ @as(i32, 800), @as(i32, 500), wire.Array{ .bytes = &.{ 4, 0, 0, 0, 1, 0, 0, 0 } } });
    try c.event(xdg_surface, p.xdg_surface.configure, .{@as(u32, 77)});
    try c.flush();
    try window.show();
    var created = try c.expect(compositor_id, p.compositor.create_surface);
    try testing.expectEqual(surface, try created.uint());
    var role = try c.expect(wm_base, p.wm_base.get_xdg_surface);
    try testing.expectEqual(xdg_surface, try role.uint());
    try testing.expectEqual(surface, try role.uint());
    _ = try c.expect(xdg_surface, p.xdg_surface.get_toplevel);
    var title = try c.expect(toplevel, p.toplevel.set_title);
    try testing.expectEqualStrings("Título", try title.string());
    var app = try c.expect(toplevel, p.toplevel.set_app_id);
    try testing.expectEqualStrings("dracma", try app.string());
    var min = try c.expect(toplevel, p.toplevel.set_min_size);
    try testing.expectEqual(decoration.min_size[0], try min.int());
    _ = try c.expect(surface, p.surface.commit);
    var ack = try c.expect(xdg_surface, p.xdg_surface.ack_configure);
    try testing.expectEqual(77, try ack.uint());
    try testing.expectEqual([2]i32{ 800, 500 }, window.size);
    try testing.expect(window.maximized);
}

test "a compositor without a global the window needs is not supported" {
    const both = try fake.pair("x");
    var window = both[0];
    var c = both[1];
    defer window.close();
    defer c.close();
    try c.event(registry, p.registry.global, .{ @as(u32, 1), @as(s, "wl_compositor"), @as(u32, 3) });
    try c.event(registry, p.registry.global, .{ @as(u32, 2), @as(s, "wl_shm"), @as(u32, 1) });
    try c.event(registry, p.registry.global, .{ @as(u32, 3), @as(s, "xdg_wm_base"), @as(u32, 1) });
    try c.event(3, p.callback.done, .{@as(u32, 0)});
    try c.flush();
    try testing.expectError(error.Unsupported, window.bindGlobals());
}

test "only the first seat, and at most eight outputs, are bound" {
    const both = try fake.pair("x");
    var window = both[0];
    var c = both[1];
    defer window.close();
    defer c.close();
    try c.event(registry, p.registry.global, .{ @as(u32, 1), @as(s, "wl_seat"), @as(u32, 1) });
    try c.event(registry, p.registry.global, .{ @as(u32, 2), @as(s, "wl_seat"), @as(u32, 1) });
    for (0..9) |n| try c.event(registry, p.registry.global, .{ @as(u32, @intCast(10 + n)), @as(s, "wl_output"), @as(u32, 1) });
    try c.event(3, p.callback.done, .{@as(u32, 0)});
    try c.flush();
    try testing.expectError(error.Unsupported, window.bindGlobals());
    try testing.expectEqual(4, window.id(.seat));
    try testing.expectEqual(windows.max_outputs, window.output_count);
}

test "a smaller configure keeps the smallest size, and a zero one keeps the size" {
    var o = try opened();
    defer done(&o);
    try testing.expectEqual(windows.default_size, o.window.size);
    try o.compositor.event(toplevel, p.toplevel.configure, .{ @as(i32, 10), @as(i32, 0), wire.Array{ .bytes = &.{ 3, 0, 0, 0 } } });
    try o.compositor.event(xdg_surface, p.xdg_surface.configure, .{@as(u32, 2)});
    try o.compositor.deliver(&o.window);
    try testing.expectEqual([2]i32{ decoration.min_size[0], windows.default_size[1] }, o.window.size);
    try testing.expect(!o.window.maximized);
    try o.compositor.event(toplevel, p.toplevel.configure, .{ @as(i32, 0), @as(i32, 0), wire.Array{ .bytes = &.{ 2, 0, 0, 0 } } });
    try o.compositor.event(toplevel, 3, .{});
    try o.compositor.deliver(&o.window);
    try testing.expect(o.window.maximized);
}

test "the compositor's ping gets a pong, its close closes, and other events change nothing" {
    var o = try opened();
    defer done(&o);
    try o.compositor.event(wm_base, p.wm_base.ping, .{@as(u32, 99)});
    try o.compositor.event(p.display_id, p.display.delete_id, .{@as(u32, 3)});
    try o.compositor.event(shm_id, 0, .{@as(u32, 0)});
    try o.compositor.event(output, 0, .{});
    try o.compositor.event(500, 0, .{});
    try o.compositor.deliver(&o.window);
    var pong = try o.compositor.expect(wm_base, p.wm_base.pong);
    try testing.expectEqual(99, try pong.uint());
    try testing.expect(!o.window.closed);
    try o.compositor.event(toplevel, p.toplevel.close, .{});
    try o.compositor.deliver(&o.window);
    try testing.expect(o.window.closed);
}

test "an error of the compositor stops the window and is kept" {
    var o = try opened();
    defer done(&o);
    try o.compositor.event(p.display_id, p.display.error_event, .{ @as(u32, surface), @as(u32, 2), @as(s, "invalid scale") });
    try o.compositor.flush();
    try testing.expectError(error.Protocol, o.window.wait());
    try testing.expectEqual(surface, o.window.fault.object);
    try testing.expectEqual(2, o.window.fault.code);
    try testing.expectEqualStrings("invalid scale", o.window.fault.text[0..o.window.fault.len]);
}

test "the scale is the compositor's preferred one, or the largest of the outputs the window is on" {
    var o = try opened();
    defer done(&o);
    o.window.dirty = false;
    try o.compositor.event(output, p.output.scale, .{@as(i32, 2)});
    try o.compositor.event(surface, p.surface.enter, .{@as(u32, output)});
    try o.compositor.deliver(&o.window);
    try testing.expectEqual(2, o.window.scale);
    try testing.expect(o.window.dirty);
    o.window.dirty = false;
    try o.compositor.event(surface, p.surface.enter, .{@as(u32, 600)});
    try o.compositor.deliver(&o.window);
    try testing.expect(!o.window.dirty);
    try o.compositor.event(surface, p.surface.leave, .{@as(u32, output)});
    try o.compositor.deliver(&o.window);
    try testing.expectEqual(1, o.window.scale);
    try o.compositor.event(surface, p.surface.enter, .{@as(u32, output)});
    try o.compositor.event(registry, p.registry.global_remove, .{@as(u32, 99)});
    try o.compositor.event(registry, p.registry.global_remove, .{@as(u32, 5)});
    try o.compositor.deliver(&o.window);
    try testing.expectEqual(0, o.window.output_count);
    try testing.expectEqual(1, o.window.scale);
    try o.compositor.event(surface, p.surface.preferred_buffer_scale, .{@as(i32, 3)});
    try o.compositor.deliver(&o.window);
    try testing.expectEqual(3, o.window.scale);
}

/// The window with a pointer, over `at` in logical pixels.
fn pointAt(o: *Opened, at: [2]i32) !void {
    try o.compositor.event(pointer, p.pointer.motion, .{ @as(u32, 0), at[0] * 256 + 128, at[1] * 256 });
    try o.compositor.deliver(&o.window);
}

fn press(o: *Opened, button: u32, state: u32, time: u32) !void {
    try o.compositor.event(pointer, p.pointer.button, .{ @as(u32, 40), time, button, state });
    try o.compositor.deliver(&o.window);
}

fn withPointer() !Opened {
    var o = try opened();
    errdefer done(&o);
    try o.compositor.event(seat, p.seat.capabilities, .{@as(u32, 2)});
    try o.compositor.deliver(&o.window);
    try testing.expectEqual(0, o.window.id(.pointer));
    try o.compositor.event(seat, p.seat.capabilities, .{@as(u32, 3)});
    try o.compositor.event(seat, p.seat.capabilities, .{@as(u32, 3)});
    try o.compositor.deliver(&o.window);
    var get = try o.compositor.expect(seat, p.seat.get_pointer);
    try testing.expectEqual(pointer, try get.uint());
    try testing.expect(try o.compositor.quiet());
    return o;
}

test "the pointer over the close button redraws it, and a press there closes" {
    var o = try withPointer();
    defer done(&o);
    o.window.dirty = false;
    try o.compositor.event(pointer, p.pointer.enter, .{ @as(u32, 1), @as(u32, surface), @as(i32, 100 * 256), @as(i32, 100 * 256) });
    try o.compositor.deliver(&o.window);
    try testing.expect(o.window.pointer.hover.eql(.content));
    try pointAt(&o, .{ 100, 20 });
    try testing.expect(o.window.pointer.hover.eql(.title));
    try testing.expect(!o.window.dirty);
    try pointAt(&o, .{ windows.default_size[0] - 20, 20 });
    try testing.expect(o.window.dirty);
    o.window.dirty = false;
    try o.compositor.event(pointer, p.pointer.leave, .{ @as(u32, 2), @as(u32, surface) });
    try o.compositor.event(pointer, 9, .{});
    try o.compositor.deliver(&o.window);
    try testing.expect(o.window.dirty);
    try pointAt(&o, .{ windows.default_size[0] - 20, 20 });
    try press(&o, p.pointer.left_button, 0, 1);
    try press(&o, p.pointer.left_button + 1, 1, 1);
    try testing.expect(!o.window.closed);
    try press(&o, p.pointer.left_button, 1, 1);
    try testing.expect(o.window.closed);
}

test "a press on the title moves, two soon after maximize and restore, and the edges resize" {
    var o = try withPointer();
    defer done(&o);
    try pointAt(&o, .{ 200, 20 });
    try press(&o, p.pointer.left_button, 1, 1000);
    var move = try o.compositor.expect(toplevel, p.toplevel.move);
    try testing.expectEqual(seat, try move.uint());
    try testing.expectEqual(40, try move.uint());
    try press(&o, p.pointer.left_button, 1, 1200);
    _ = try o.compositor.expect(toplevel, p.toplevel.set_maximized);
    o.window.maximized = true;
    try press(&o, p.pointer.left_button, 1, 3000);
    _ = try o.compositor.expect(toplevel, p.toplevel.move);
    try press(&o, p.pointer.left_button, 1, 3100);
    _ = try o.compositor.expect(toplevel, p.toplevel.unset_maximized);
    o.window.maximized = false;
    try pointAt(&o, .{ 2, 300 });
    try press(&o, p.pointer.left_button, 1, 5000);
    var resize = try o.compositor.expect(toplevel, p.toplevel.resize);
    _ = try resize.uint();
    _ = try resize.uint();
    try testing.expectEqual(@intFromEnum(decoration.Edge.left), try resize.uint());
    try pointAt(&o, .{ 300, 300 });
    try press(&o, p.pointer.left_button, 1, 6000);
    try testing.expect(try o.compositor.quiet());
    try pointAt(&o, .{ 300, 20 });
    try press(&o, p.pointer.left_button, 1, 7000);
    try press(&o, p.pointer.left_button, 1, 9000);
    _ = try o.compositor.expect(toplevel, p.toplevel.move);
    _ = try o.compositor.expect(toplevel, p.toplevel.move);
}

fn expectPool(c: *Compositor, id: u32, buffers: [2]u32, size: [2]i32) !void {
    var pool = try c.expect(shm_id, p.shm.create_pool);
    try testing.expectEqual(id, try pool.uint());
    try testing.expectEqual(2 * size[0] * size[1] * 4, try pool.int());
    _ = std.os.linux.close(try c.end.takeFd());
    for (buffers, 0..) |buffer, n| {
        var args = try c.expect(id, p.shm_pool.create_buffer);
        try testing.expectEqual(buffer, try args.uint());
        try testing.expectEqual(@as(i32, @intCast(n)) * size[0] * size[1] * 4, try args.int());
        try testing.expectEqual(size[0], try args.int());
        try testing.expectEqual(size[1], try args.int());
        try testing.expectEqual(size[0] * 4, try args.int());
        try testing.expectEqual(p.shm.argb8888, try args.uint());
    }
}

fn expectFrame(c: *Compositor, buffer: u32, scale: i32, size: [2]i32) !void {
    var attach = try c.expect(surface, p.surface.attach);
    try testing.expectEqual(buffer, try attach.uint());
    var scaled = try c.expect(surface, p.surface.set_buffer_scale);
    try testing.expectEqual(scale, try scaled.int());
    var damage = try c.expect(surface, p.surface.damage_buffer);
    _ = try damage.int();
    _ = try damage.int();
    try testing.expectEqual(size[0], try damage.int());
    try testing.expectEqual(size[1], try damage.int());
    _ = try c.expect(surface, p.surface.commit);
}

test "frames are drawn in two buffers of the size times the scale, while the compositor is not reading them" {
    var o = try opened();
    defer done(&o);
    const first = (try o.window.canvas()).?;
    try testing.expectEqual(960 * 640, first.pixels.len);
    @memset(first.pixels, 0xFF336699);
    try o.window.present(first);
    try expectPool(&o.compositor, 12, .{ 13, 14 }, windows.default_size);
    try expectFrame(&o.compositor, 13, 1, windows.default_size);
    try testing.expectEqual(null, try o.window.canvas());
    o.window.dirty = true;
    const second = (try o.window.canvas()).?;
    try testing.expectEqual(1, second.index);
    try o.window.present(second);
    try expectFrame(&o.compositor, 14, 1, windows.default_size);
    o.window.dirty = true;
    try testing.expectEqual(null, try o.window.canvas());
    try o.compositor.event(13, p.buffer.release, .{});
    try o.compositor.deliver(&o.window);
    try testing.expectEqual(0, (try o.window.canvas()).?.index);
    try o.compositor.event(surface, p.surface.preferred_buffer_scale, .{@as(i32, 2)});
    try o.compositor.deliver(&o.window);
    const large = (try o.window.canvas()).?;
    try testing.expectEqual(1920, large.width);
    try o.window.present(large);
    _ = try o.compositor.expect(13, p.buffer.destroy);
    _ = try o.compositor.expect(14, p.buffer.destroy);
    _ = try o.compositor.expect(12, p.shm_pool.destroy);
    try expectPool(&o.compositor, 15, .{ 16, 17 }, .{ 1920, 1280 });
    try expectFrame(&o.compositor, 16, 2, .{ 1920, 1280 });
}

test "with cursor shapes, the cursor over the window is the arrow, or the one that resizes the edge under it" {
    const both = try fake.pair("x");
    var window = both[0];
    var c = both[1];
    defer window.close();
    defer c.close();
    try c.event(registry, p.registry.global, .{ @as(u32, 1), @as(s, "wl_compositor"), @as(u32, 4) });
    try c.event(registry, p.registry.global, .{ @as(u32, 2), @as(s, "wl_shm"), @as(u32, 1) });
    try c.event(registry, p.registry.global, .{ @as(u32, 3), @as(s, "xdg_wm_base"), @as(u32, 1) });
    try c.event(registry, p.registry.global, .{ @as(u32, 4), @as(s, "wl_seat"), @as(u32, 1) });
    try c.event(registry, p.registry.global, .{ @as(u32, 5), @as(s, p.cursor_shape.interface), @as(u32, 1) });
    try c.event(3, p.callback.done, .{@as(u32, 0)});
    try c.flush();
    try window.bindGlobals();
    for (0..7) |_| _ = try c.any();
    try c.event(7, p.seat.capabilities, .{@as(u32, 1)});
    try c.deliver(&window);
    _ = try c.expect(7, p.seat.get_pointer);
    var device = try c.expect(8, p.cursor_shape.get_pointer);
    try testing.expectEqual(10, try device.uint());
    try testing.expectEqual(9, try device.uint());
    const cursor = 10;
    const pointed = [_]struct { at: [2]i32, shape: u32 }{
        .{ .at = .{ 100, 100 }, .shape = p.cursor_shape.default },
        .{ .at = .{ 100, 2 }, .shape = p.cursor_shape.n_resize },
        .{ .at = .{ 100, 638 }, .shape = p.cursor_shape.s_resize },
        .{ .at = .{ 1, 100 }, .shape = p.cursor_shape.w_resize },
        .{ .at = .{ 958, 100 }, .shape = p.cursor_shape.e_resize },
        .{ .at = .{ 1, 1 }, .shape = p.cursor_shape.nw_resize },
        .{ .at = .{ 958, 1 }, .shape = p.cursor_shape.ne_resize },
        .{ .at = .{ 1, 638 }, .shape = p.cursor_shape.sw_resize },
        .{ .at = .{ 958, 638 }, .shape = p.cursor_shape.se_resize },
    };
    try c.event(9, p.pointer.enter, .{ @as(u32, 31), @as(u32, 0), pointed[0].at[0] * 256, pointed[0].at[1] * 256 });
    for (pointed[1..]) |point| try c.event(9, p.pointer.motion, .{ @as(u32, 0), point.at[0] * 256, point.at[1] * 256 });
    try c.event(9, p.pointer.motion, .{ @as(u32, 0), @as(i32, 958 * 256), @as(i32, 639 * 256) });
    try c.deliver(&window);
    for (pointed) |point| {
        var shape = try c.expect(cursor, p.cursor_shape.set_shape);
        try testing.expectEqual(31, try shape.uint());
        try testing.expectEqual(point.shape, try shape.uint());
    }
    try testing.expect(try c.quiet());
}
