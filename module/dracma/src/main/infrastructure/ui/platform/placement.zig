//! Where the window opens and how big, from the monitor it opens on: half of the monitor when it is Full HD or
//! smaller, Full HD when it is bigger, in the middle of it. In pixels of the monitor (physical); on Wayland, in logical
//! pixels and never less than `least`, while the monitor has them.

/// The size of a Full HD monitor, and of the window on any monitor bigger than that.
pub const full_hd: [2]u32 = .{ 1920, 1080 };

/// The least a window starts with on Wayland, in logical pixels. The scale a monitor says is whole: a fractional one comes
/// rounded up (2 for 1.5), and half of the monitor over it would be too small for the screens.
pub const least: [2]i32 = .{ 960, 640 };

/// A rectangle of the screen: a monitor, or the window on it.
pub const Rect = struct { x: i32 = 0, y: i32 = 0, width: u32, height: u32 };

/// The window's size on a monitor of `monitor` pixels: Full HD when the monitor is bigger on both sides (a Full HD
/// window fits in it with room left), half of the monitor otherwise (Full HD or smaller, or bigger on one side only).
pub fn size(monitor: [2]u32) [2]u32 {
    if (monitor[0] > full_hd[0] and monitor[1] > full_hd[1]) return full_hd;
    return .{ @max(monitor[0] / 2, 1), @max(monitor[1] / 2, 1) };
}

/// The window of `size` in the middle of `monitor`.
pub fn center(monitor: Rect, window: [2]u32) Rect {
    const free_x = @as(i64, monitor.width) - window[0];
    const free_y = @as(i64, monitor.height) - window[1];
    return .{
        .x = @intCast(monitor.x + @divFloor(free_x, 2)),
        .y = @intCast(monitor.y + @divFloor(free_y, 2)),
        .width = window[0],
        .height = window[1],
    };
}

/// The window for `monitor`: its size, in the middle.
pub fn place(monitor: Rect) Rect {
    return center(monitor, size(.{ monitor.width, monitor.height }));
}

/// `pixels` of a monitor of integer `scale` (`wl_output.scale`) in logical pixels, as Wayland sizes a window.
pub fn logical(pixels: [2]u32, scale: u32) [2]i32 {
    const divisor = @max(scale, 1);
    return .{ @intCast(@max(pixels[0] / divisor, 1)), @intCast(@max(pixels[1] / divisor, 1)) };
}

/// The window's size on Wayland, in logical pixels, on a monitor of `pixels` and `scale`: `least` or more, up to the monitor.
pub fn wayland(pixels: [2]u32, scale: u32) [2]i32 {
    const wanted = logical(size(pixels), scale);
    const monitor = logical(pixels, scale);
    return .{ @min(@max(wanted[0], least[0]), monitor[0]), @min(@max(wanted[1], least[1]), monitor[1]) };
}
