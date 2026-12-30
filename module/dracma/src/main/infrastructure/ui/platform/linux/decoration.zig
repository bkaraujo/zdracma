//! The window's own decoration: GNOME does not draw a title bar, so the client does (a compositor that does, like KDE's,
//! is asked to, and this is not drawn). Layout and hit testing are in logical pixels, as the compositor's window is;
//! drawing is in physical ones, at the scale of the surface (1/120).
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const Color = commands.Color;
const Rect = commands.Rect;
const layouts = @import("infrastructure/ui/gfx/text/layout.zig");

/// Height of the title bar, in logical pixels as the other sizes here.
pub const title_height = 32;
/// Width of each button of the bar.
pub const button_width = 40;
/// Thickness of the invisible border where the window is resized from, inside the window.
pub const grab = 5;
/// Space before the title.
pub const title_margin = 12;

/// What a point of the window is on: `none` is outside, `content` the app's area, the sides and corners resize.
pub const Part = enum { none, content, title, close, maximize, minimize, top, bottom, left, right, top_left, top_right, bottom_left, bottom_right };

/// What the decoration depends on: the window's size in logical pixels and its state.
pub const Frame = struct { width: i32, height: i32, maximized: bool = false, active: bool = true };

/// The `xdg_toplevel.resize_edge` of a part that resizes, null for the others.
pub fn edge(part: Part) ?u32 {
    return switch (part) {
        .top => 1,
        .bottom => 2,
        .left => 4,
        .top_left => 5,
        .bottom_left => 6,
        .right => 8,
        .top_right => 9,
        .bottom_right => 10,
        else => null,
    };
}

/// What is at `x, y` (logical, from the window's top left corner).
pub fn hit(frame: Frame, x: i32, y: i32) Part {
    if (x < 0 or y < 0 or x >= frame.width or y >= frame.height) return .none;
    if (!frame.maximized) {
        if (border(frame, x, y)) |part| return part;
    }
    if (y >= title_height) return .content;
    const from_right = frame.width - x;
    if (from_right <= button_width) return .close;
    if (from_right <= 2 * button_width) return .maximize;
    if (from_right <= 3 * button_width) return .minimize;
    return .title;
}

/// The grab area the point is in, null in the middle: 0 near the low side, 2 near the high one, 1 between.
fn band(position: i32, length: i32) usize {
    if (position < grab) return 0;
    return if (position >= length - grab) 2 else 1;
}

fn border(frame: Frame, x: i32, y: i32) ?Part {
    const table = [3][3]?Part{
        .{ .top_left, .top, .top_right },
        .{ .left, null, .right },
        .{ .bottom_left, .bottom, .bottom_right },
    };
    return table[band(y, frame.height)][band(x, frame.width)];
}

/// The client's area, in logical pixels: what the title bar leaves, all of it when there is no bar.
pub fn content(frame: Frame, decorated: bool) Rect {
    const bar: i32 = if (decorated) title_height else 0;
    return .{ .x = 0, .y = bar, .w = frame.width, .h = @max(frame.height - bar, 0) };
}

/// Logical to physical pixels, rounded.
pub fn pixels(value: i32, scale: u16) i32 {
    return @intCast(@divFloor(@as(i64, value) * scale + 60, 120));
}

/// The title and where it is cut: set in the font of the bar, in physical pixels.
pub const Title = struct { laid: layouts.Laid, style: layouts.Style };

/// The room of the title in physical pixels.
pub fn titleWidth(frame: Frame, scale: u16) i32 {
    return @max(pixels(frame.width - 3 * button_width - 2 * title_margin, scale), 0);
}

/// The colors of the bar, its ink (title and icons) and the outline; `active` is with the window in focus.
const palette = struct {
    const bar_active: Color = .{ .r = 236, .g = 236, .b = 238, .a = 255 };
    const bar_inactive: Color = .{ .r = 246, .g = 246, .b = 247, .a = 255 };
    const ink_active: Color = .{ .r = 36, .g = 36, .b = 40, .a = 255 };
    const ink_inactive: Color = .{ .r = 130, .g = 130, .b = 136, .a = 255 };
    const outline: Color = .{ .r = 190, .g = 190, .b = 196, .a = 255 };
    const hover: Color = .{ .r = 214, .g = 214, .b = 218, .a = 255 };
    const hover_close: Color = .{ .r = 224, .g = 64, .b = 64, .a = 255 };
    const on_close: Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };
};

/// What is drawn: the frame, the scale of the surface and the part under the pointer.
pub const View = struct { frame: Frame, scale: u16, hover: Part = .none };

/// Where the commands go, and with what ink and scale.
const Pen = struct { list: *commands.List, scratch: Allocator, ink: Color, scale: u16 };

/// The commands of the bar, the buttons and the outline.
pub fn build(list: *commands.List, scratch: Allocator, view: View, title: Title) !void {
    const frame = view.frame;
    const pen: Pen = .{
        .list = list,
        .scratch = scratch,
        .ink = if (frame.active) palette.ink_active else palette.ink_inactive,
        .scale = view.scale,
    };
    const bar = pixels(title_height, view.scale);
    const background = if (frame.active) palette.bar_active else palette.bar_inactive;
    try list.fill(scratch, .{ .rect = .{ .x = 0, .y = 0, .w = pixels(frame.width, view.scale), .h = bar }, .color = background });
    const origin: [2]i32 = .{ pixels(title_margin, view.scale), @divFloor(bar - title.laid.height, 2) };
    try layouts.emit(list, scratch, title.laid, title.style, origin, pen.ink);
    try buttons(pen, view);
    if (frame.maximized) return;
    const whole: Rect = .{ .x = 0, .y = 0, .w = pixels(frame.width, view.scale), .h = pixels(frame.height, view.scale) };
    try list.border(scratch, .{ .rect = whole, .width = @intCast(@max(pixels(1, view.scale), 1)), .color = palette.outline });
}

fn buttons(pen: Pen, view: View) !void {
    const parts = [_]Part{ .close, .maximize, .minimize };
    for (parts, 1..) |part, number| {
        const area = button(view, @intCast(number));
        const lit = view.hover == part;
        if (lit) try pen.list.fill(pen.scratch, .{ .rect = area, .color = if (part == .close) palette.hover_close else palette.hover });
        var drawn = pen;
        if (lit and part == .close) drawn.ink = palette.on_close;
        try icon(drawn, part, area, view.frame.maximized);
    }
}

/// The button `number` from the right (1 is the close button), in physical pixels.
fn button(view: View, number: i32) Rect {
    const wide = pixels(button_width, view.scale);
    return .{ .x = pixels(view.frame.width, view.scale) - number * wide, .y = 0, .w = wide, .h = pixels(title_height, view.scale) };
}

fn icon(pen: Pen, part: Part, area: Rect, maximized: bool) !void {
    const size = @divFloor(area.h, 3);
    const x = area.x + @divFloor(area.w - size, 2);
    const y = area.y + @divFloor(area.h - size, 2);
    const width: u16 = @intCast(@max(@divFloor(area.h, 24), 1));
    const box: Rect = .{ .x = x, .y = y, .w = size, .h = size };
    switch (part) {
        .close => try cross(pen, box, width),
        .minimize => try stroke(pen, .{ x, y + size }, .{ x + size, y + size }, width),
        else => try pen.list.border(pen.scratch, .{ .rect = box, .width = width, .color = pen.ink }),
    }
    if (part == .maximize and maximized) {
        const back: Rect = .{ .x = x + width * 2, .y = y - width * 2, .w = size, .h = size };
        try pen.list.border(pen.scratch, .{ .rect = back, .width = width, .color = pen.ink });
    }
}

fn cross(pen: Pen, box: Rect, width: u16) !void {
    const far_x = box.x + box.w;
    const far_y = box.y + box.h;
    try stroke(pen, .{ box.x, box.y }, .{ far_x, far_y }, width);
    try stroke(pen, .{ far_x, box.y }, .{ box.x, far_y }, width);
}

fn stroke(pen: Pen, from: [2]i32, to: [2]i32, width: u16) !void {
    const one = commands.one;
    try pen.list.line(pen.scratch, .{
        .from = .{ .x = from[0] * one, .y = from[1] * one },
        .to = .{ .x = to[0] * one, .y = to[1] * one },
        .width = @as(commands.Fixed, width) * one,
        .color = pen.ink,
    });
}
