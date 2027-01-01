//! The types of `platform/linux/cursor`.
const std = @import("std");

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
pub const Made = struct { buffer: u32, pixels: []u32, hot: [2]i32, scale: i32 };

/// The pointer's image in the session: which one is shown, and the ones made from the theme, kept until `deinit`.
pub const Cursor = struct {
    /// Of the last `wl_pointer.enter`: what setting the image asks for.
    serial: u32 = 0,
    /// The shape set since the pointer entered; null after it left.
    shown: ?Shape = null,
    made: std.EnumArray(Shape, ?Made) = .initFill(null),
};
