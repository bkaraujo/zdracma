//! The pointer's image over the window: an arrow over the app and the title bar, a double arrow over each border and
//! corner the window is resized from. With `wp_cursor_shape_v1` (GNOME 48, KDE 6) the compositor draws it from its own
//! theme; without it (GNOME 46 of Ubuntu 24.04) the image comes from the system's cursor theme (`Source`), each shape
//! made once into a buffer and set on a surface of its own. It is set on each `enter`, and whenever the part under the
//! pointer asks for another.
const std = @import("std");

const decoration = @import("infrastructure/ui/platform/linux/decoration.zig");
const protocol = @import("infrastructure/ui/platform/linux/protocol.zig");
const sessions = @import("infrastructure/ui/platform/linux/session.zig");
const Error = sessions.Error;
const Session = sessions.Session;

/// The shapes of `wp_cursor_shape_device_v1`, by their numbers there.
pub const Shape = enum(u32) {
    default = 1,
    e_resize = 18,
    n_resize = 19,
    ne_resize = 20,
    nw_resize = 21,
    s_resize = 22,
    se_resize = 23,
    sw_resize = 24,
    w_resize = 25,
};

/// An image of a theme: premultiplied ARGB, the hot spot from its top left corner, in its pixels.
pub const Image = struct { width: u32, height: u32, hot: [2]u32, pixels: []const u32 };

/// Where the images come from when the compositor draws no shapes: the one of `shape` nearest `size` pixels, null when
/// the theme has none.
pub const Source = struct {
    context: *anyopaque,
    loadFn: *const fn (context: *anyopaque, shape: Shape, size: u32) ?Image,
};

/// A shape made into a buffer: the memory behind it, the hot spot and the scale, in the surface's terms.
const Made = struct { buffer: u32, pixels: []u32, hot: [2]i32, scale: i32 };

/// The pointer's image in the session: which one is shown, and the ones made from the theme, kept until `deinit`.
pub const Cursor = struct {
    /// Of the last `wl_pointer.enter`: what setting the image asks for.
    serial: u32 = 0,
    /// The shape set since the pointer entered; null after it left.
    shown: ?Shape = null,
    made: std.EnumArray(Shape, ?Made) = .initFill(null),
};

/// The shape over `part`: a double arrow on a border or a corner, the arrow elsewhere.
pub fn of(part: decoration.Part) Shape {
    return switch (part) {
        .top => .n_resize,
        .bottom => .s_resize,
        .left => .w_resize,
        .right => .e_resize,
        .top_left => .nw_resize,
        .top_right => .ne_resize,
        .bottom_left => .sw_resize,
        .bottom_right => .se_resize,
        else => .default,
    };
}

/// With the pointer, the object that sets its shape, when the compositor has them.
pub fn attach(session: *Session, pointer: u32) Error!void {
    if (session.globals.get(.cursor_shape_manager) == null) return;
    const bound = session.ids.get(.cursor_shape_manager);
    const manager = if (bound != 0) bound else try session.bind(.cursor_shape_manager);
    _ = try session.child(.cursor_shape_device, manager, protocol.cursor_shape_manager_get_pointer, .{pointer});
}

/// The pointer is gone: so is the object of its shape.
pub fn detach(session: *Session) Error!void {
    entered(session, 0);
    const device = session.ids.get(.cursor_shape_device);
    if (device == 0) return;
    session.ids.set(.cursor_shape_device, 0);
    try session.out.send(device, protocol.cursor_shape_device_destroy, .{});
}

/// The pointer entered with `serial`, or left (0): the shape is set again on the next part it is over.
pub fn entered(session: *Session, serial: u32) void {
    session.pointer.cursor.serial = serial;
    session.pointer.cursor.shown = null;
}

/// The pointer is over a part that wants `shape`; nothing when it is the one shown, or there is no image of it.
pub fn show(session: *Session, shape: Shape) Error!void {
    const cursor = &session.pointer.cursor;
    if (cursor.shown == shape or cursor.serial == 0) return;
    cursor.shown = shape;
    const device = session.ids.get(.cursor_shape_device);
    if (device != 0) return session.out.send(device, protocol.cursor_shape_device_set_shape, .{ cursor.serial, @intFromEnum(shape) });
    const made = try imageOf(session, shape) orelse return;
    const surface = session.ids.get(.cursor_surface);
    try session.out.send(surface, @intFromEnum(protocol.Surface.attach), .{ made.buffer, @as(i32, 0), @as(i32, 0) });
    try session.out.send(surface, @intFromEnum(protocol.Surface.set_buffer_scale), .{made.scale});
    try session.out.send(surface, @intFromEnum(protocol.Surface.damage_buffer), .{ @as(i32, 0), @as(i32, 0), max, max });
    try session.out.send(surface, @intFromEnum(protocol.Surface.commit), .{});
    try session.out.send(session.ids.get(.pointer), protocol.pointer_set_cursor, .{ cursor.serial, surface, made.hot[0], made.hot[1] });
}

/// Damage of this size covers the whole image, whatever its own.
const max: i32 = std.math.maxInt(i32);

/// The buffer of `shape`, made the first time from the theme; null without a theme or an image of it.
fn imageOf(session: *Session, shape: Shape) Error!?Made {
    if (session.pointer.cursor.made.get(shape)) |made| return made;
    const source = session.system.cursors orelse return null;
    const whole: u32 = @max(1, (session.geometry.scale + 119) / 120);
    const found = source.loadFn(source.context, shape, 24 * whole) orelse return null;
    // The buffer of a surface at scale `whole` must be a multiple of it; an image that is not is shown at 1.
    const scale = if (found.width % whole == 0 and found.height % whole == 0) whole else 1;
    const memory = session.buffers.source;
    const bytes = found.pixels.len * 4;
    const mapping = try memory.createFn(memory.context, bytes);
    errdefer memory.destroyFn(memory.context, mapping.pixels);
    @memcpy(mapping.pixels, found.pixels);
    const pool = try session.objects.create(.pool);
    errdefer session.objects.remove(pool);
    const length: i32 = @intCast(bytes);

    const wire = @import("infrastructure/ui/platform/linux/wire.zig");
    try session.out.send(session.ids.get(.shm), protocol.shm_create_pool, .{ pool, wire.Fd{ .fd = mapping.fd }, length });
    const buffer = try session.objects.create(.buffer);
    errdefer session.objects.remove(buffer);
    const size: [3]i32 = .{ @intCast(found.width), @intCast(found.height), @intCast(found.width * 4) };
    try session.out.send(pool, protocol.pool_create_buffer, .{ buffer, @as(i32, 0), size[0], size[1], size[2], protocol.shm_format_argb8888 });
    try session.out.send(pool, protocol.pool_destroy, .{});
    const compositor = session.ids.get(.compositor);
    if (session.ids.get(.cursor_surface) == 0) _ = try session.child(.cursor_surface, compositor, protocol.compositor_create_surface, .{});
    const hot: [2]i32 = .{ @intCast(found.hot[0] / scale), @intCast(found.hot[1] / scale) };
    const made: Made = .{ .buffer = buffer, .pixels = mapping.pixels, .hot = hot, .scale = @intCast(scale) };
    session.pointer.cursor.made.set(shape, made);
    return made;
}

/// The memory of the images made.
pub fn deinit(session: *Session) void {
    const memory = session.buffers.source;
    for (std.enums.values(Shape)) |shape| {
        const made = session.pointer.cursor.made.get(shape) orelse continue;
        memory.destroyFn(memory.context, made.pixels);
    }
}
