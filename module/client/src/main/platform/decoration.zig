//! The window's own frame, where the system draws none (GNOME under Wayland): a title bar with the title and a close
//! button, and a band at the edges to resize by. Sizes in logical pixels; the drawing is in physical ones, at an
//! integer scale.
const std = @import("std");
const commands = @import("gfx/commands.zig");
const fonts = @import("gfx/font/font.zig");
const layouts = @import("gfx/text/layout.zig");
const Allocator = std.mem.Allocator;
const Rect = commands.Rect;

pub const bar_height = 36;
pub const close_width = 44;
/// The band at the edges that resizes.
pub const border = 6;
/// How far along an edge from a corner the corner reaches.
pub const corner = 16;
/// The smallest window.
pub const min_size = [2]i32{ 2 * close_width + 2 * corner, bar_height + 2 * corner };

/// Which edges a resize moves; the values are the ones of `xdg_toplevel.resize_edge`.
pub const Edge = enum(u32) {
    top = 1,
    bottom = 2,
    left = 4,
    top_left = 5,
    bottom_left = 6,
    right = 8,
    top_right = 9,
    bottom_right = 10,
};

/// The part of the window under a point.
pub const Part = union(enum) {
    content,
    title,
    close,
    edge: Edge,

    pub fn eql(a: Part, b: Part) bool {
        return std.meta.eql(a, b);
    }
};

/// The part of a window of `size` at `point`; a maximized window has no edges to resize.
pub fn hit(size: [2]i32, point: [2]i32, maximized: bool) Part {
    if (!maximized) {
        if (edgeAt(size, point)) |edge| return .{ .edge = edge };
    }
    if (point[1] >= bar_height) return .content;
    if (point[0] >= size[0] - close_width) return .close;
    return .title;
}

fn edgeAt(size: [2]i32, point: [2]i32) ?Edge {
    const x = point[0];
    const y = point[1];
    if (x >= border and y >= border and x < size[0] - border and y < size[1] - border) return null;
    const across: u32 = if (x < corner) 4 else if (x >= size[0] - corner) 8 else 0;
    const along: u32 = if (y < corner) 1 else if (y >= size[1] - corner) 2 else 0;
    return @enumFromInt(across | along);
}

pub const Look = struct {
    title: []const u8,
    /// The part under the pointer: the close button turns red under it.
    hover: Part = .content,
    /// Integer: physical pixels per logical one.
    scale: i32 = 1,
};

const bar_color: commands.Color = .{ .r = 235, .g = 235, .b = 235, .a = 255 };
const line_color: commands.Color = .{ .r = 208, .g = 208, .b = 208, .a = 255 };
const ink: commands.Color = .{ .r = 40, .g = 40, .b = 40, .a = 255 };
const white: commands.Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };
const red: commands.Color = .{ .r = 224, .g = 64, .b = 64, .a = 255 };
const title_size = 13;

/// A font and its index in the table of the glyph cache.
pub const Face = struct { font: *const fonts.Font, id: commands.FontId };

/// The commands of the frame of a window of `size`, its title in `face`, at `look.scale`; the content area is white.
pub fn draw(list: *commands.List, scratch: Allocator, face: Face, size: [2]i32, look: Look) !void {
    const s = look.scale;
    try list.fill(scratch, .{ .rect = .{ .x = 0, .y = bar_height * s, .w = size[0] * s, .h = (size[1] - bar_height) * s }, .color = white });
    try list.fill(scratch, .{ .rect = .{ .x = 0, .y = 0, .w = size[0] * s, .h = bar_height * s }, .color = bar_color });
    try list.fill(scratch, .{ .rect = .{ .x = 0, .y = (bar_height - 1) * s, .w = size[0] * s, .h = s }, .color = line_color });
    const style: layouts.Style = .{ .font = face.id, .size = title_size * 64, .scale = @intCast(s * 120) };
    const options: layouts.Options = .{ .max_width = (size[0] - 2 * close_width) * s, .max_lines = 1, .wrap = false, .alignment = .center };
    const laid = try layouts.layout(scratch, face.font, style, look.title, options);
    try layouts.emit(list, scratch, laid, style, .{ close_width * s, @divTrunc(bar_height * s - laid.height, 2) }, ink);
    try drawClose(list, scratch, size, s, look.hover.eql(.close));
}

fn drawClose(list: *commands.List, scratch: Allocator, size: [2]i32, s: i32, hover: bool) !void {
    const left = (size[0] - close_width) * s;
    if (hover) try list.fill(scratch, .{ .rect = .{ .x = left, .y = 0, .w = close_width * s, .h = (bar_height - 1) * s }, .color = red });
    const center: [2]i32 = .{ (left + @divTrunc(close_width * s, 2)) * 64, @divTrunc(bar_height * s, 2) * 64 };
    const half = 5 * s * 64;
    const color = if (hover) white else ink;
    const width = 3 * s * 32;
    for ([_]i32{ 1, -1 }) |slope| {
        const from: commands.Point = .{ .x = center[0] - half, .y = center[1] - slope * half };
        const to: commands.Point = .{ .x = center[0] + half, .y = center[1] + slope * half };
        try list.line(scratch, .{ .from = from, .to = to, .width = width, .color = color });
    }
}
