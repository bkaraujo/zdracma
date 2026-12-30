//! The drawing primitives the UI emits and a backend draws: a list of commands in physical pixels, origin at the top
//! left and y down. Whole pixels are `i32`; where there is subpixel (line ends and widths) the unit is 26.6 fixed
//! point (`Fixed`, 64 = 1 px). Colors are 8-bit RGBA, not premultiplied: the backend premultiplies when it draws.
//! The screen scale is in 1/120 (120 = 1.0).
const std = @import("std");
const Allocator = std.mem.Allocator;

/// 26.6 fixed point: 64 = 1 px.
pub const Fixed = i32;
/// One pixel.
pub const one: Fixed = 64;

pub fn fromPixels(pixels: i32) error{Overflow}!Fixed {
    return std.math.mul(Fixed, pixels, one);
}

/// The whole pixel at or before `value`.
pub fn floor(value: Fixed) i32 {
    return value >> 6;
}

/// The whole pixel at or after `value`.
pub fn ceil(value: Fixed) i32 {
    return (value >> 6) + @intFromBool(value & (one - 1) != 0);
}

/// A place between pixels, in 26.6: an end of a `Line`.
pub const Point = struct { x: Fixed, y: Fixed };

/// Whole pixels; empty when `w` or `h` is not positive.
pub const Rect = struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,

    pub const empty: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };

    pub fn isEmpty(r: Rect) bool {
        return r.w <= 0 or r.h <= 0;
    }

    pub fn right(r: Rect) i64 {
        return @as(i64, r.x) + r.w;
    }

    pub fn bottom(r: Rect) i64 {
        return @as(i64, r.y) + r.h;
    }

    /// The rectangle from `x0, y0` to `x1, y1`, empty when they are not in order.
    pub fn span(x0: i64, y0: i64, x1: i64, y1: i64) Rect {
        if (x1 <= x0 or y1 <= y0) return empty;
        return .{ .x = @intCast(x0), .y = @intCast(y0), .w = @intCast(x1 - x0), .h = @intCast(y1 - y0) };
    }

    /// Empty when they don't overlap: touching edges don't.
    pub fn intersect(a: Rect, b: Rect) Rect {
        if (a.isEmpty() or b.isEmpty()) return empty;
        return span(@max(a.x, b.x), @max(a.y, b.y), @min(a.right(), b.right()), @min(a.bottom(), b.bottom()));
    }

    /// The box around both; an empty one is left out.
    pub fn unite(a: Rect, b: Rect) Rect {
        if (a.isEmpty()) return b;
        if (b.isEmpty()) return a;
        return span(@min(a.x, b.x), @min(a.y, b.y), @max(a.right(), b.right()), @max(a.bottom(), b.bottom()));
    }

    /// Whether `b` is inside `a`; an empty `b` always is.
    pub fn contains(a: Rect, b: Rect) bool {
        if (b.isEmpty()) return true;
        return !a.isEmpty() and b.x >= a.x and b.y >= a.y and b.right() <= a.right() and b.bottom() <= a.bottom();
    }

    pub fn area(r: Rect) i64 {
        if (r.isEmpty()) return 0;
        return @as(i64, r.w) * r.h;
    }

    /// Grown by `n` on every side (shrunk when negative).
    pub fn outset(r: Rect, n: i32) Rect {
        return span(@as(i64, r.x) - n, @as(i64, r.y) - n, r.right() + n, r.bottom() + n);
    }
};

/// 8-bit RGBA, not premultiplied.
pub const Color = struct { r: u8, g: u8, b: u8, a: u8 };

/// Index in the client's table of fonts.
pub const FontId = enum(u8) { _ };
/// Names an image to the `ImageSource` of the backend, which has its pixels.
pub const ImageId = enum(u32) { _ };

/// What tells one glyph bitmap from another: two glyphs of the same key have the same pixels.
pub const GlyphKey = struct {
    font: FontId,
    /// Index of the glyph in the font, not the code point.
    glyph: u16,
    /// Logical size in 1/64 px.
    size: u16,
    /// 1/120.
    scale: u16,
    /// Horizontal position in quarters of a pixel.
    subpixel: u2,
};

/// A filled rectangle; `radius`, in pixels, rounds its corners.
pub const Fill = struct { rect: Rect, radius: u16 = 0, color: Color };
/// Drawn inside `rect`.
pub const Border = struct { rect: Rect, radius: u16 = 0, width: u16, color: Color };
/// Butt ends; `width` in 26.6.
pub const Line = struct { from: Point, to: Point, width: Fixed, color: Color };
/// `origin` is the pen position of the glyph; `bounds`, the pixels it may touch, comes from whoever makes the command.
pub const Glyph = struct { key: GlyphKey, origin: [2]i32, bounds: Rect, color: Color };
/// Scaled to fill `dest`; `generation` changes when the pixels do.
pub const Image = struct { id: ImageId, generation: u32 = 0, dest: Rect };

/// One thing to draw, in the order of the list; between a `push_clip` and its `pop_clip`, cut to the rectangle.
pub const Command = union(enum) {
    fill: Fill,
    border: Border,
    line: Line,
    glyph: Glyph,
    image: Image,
    push_clip: Rect,
    pop_clip,
};

/// Deepest clip a list may open: the backend keeps them on a fixed stack.
pub const max_depth = 32;

/// The pixels the command may touch, antialiasing fringe included; null for the clip commands.
pub fn bounds(command: Command) ?Rect {
    return switch (command) {
        .fill => |value| value.rect,
        .border => |value| value.rect,
        .line => |value| lineBounds(value),
        .glyph => |value| value.bounds,
        .image => |value| value.dest,
        .push_clip, .pop_clip => null,
    };
}

/// The pixels a line may touch: its ends, half its width and a pixel of fringe around.
pub fn lineBounds(line: Line) Rect {
    const half = @divFloor(line.width, 2) + one;
    const x0 = floor(@min(line.from.x, line.to.x) - half);
    const y0 = floor(@min(line.from.y, line.to.y) - half);
    const x1 = ceil(@max(line.from.x, line.to.x) + half);
    const y1 = ceil(@max(line.from.y, line.to.y) + half);
    return Rect.span(x0, y0, x1, y1);
}

/// Why a list refuses a command, or to finish: `Overflow` is a rectangle whose far edges do not fit an `i32`.
pub const Error = error{ UnbalancedClip, ClipTooDeep, Overflow };

/// The commands of a frame, in the frame's arena (`scratch`): it has no `deinit`. A command that draws nothing is not
/// added, so the UI cannot count on the index of a command.
pub const List = struct {
    commands: std.ArrayList(Command) = .empty,
    /// Clips open.
    depth: u8 = 0,

    pub const empty: List = .{};

    pub fn fill(self: *List, scratch: Allocator, value: Fill) (Error || Allocator.Error)!void {
        try checked(value.rect);
        if (value.rect.isEmpty() or value.color.a == 0) return;
        var limited = value;
        limited.radius = @min(value.radius, halfSide(value.rect));
        try self.commands.append(scratch, .{ .fill = limited });
    }

    /// A border as wide as half the rectangle is a fill.
    pub fn border(self: *List, scratch: Allocator, value: Border) (Error || Allocator.Error)!void {
        try checked(value.rect);
        if (value.rect.isEmpty() or value.color.a == 0 or value.width == 0) return;
        const radius = @min(value.radius, halfSide(value.rect));
        if (value.width >= halfSide(value.rect)) return self.fill(scratch, .{ .rect = value.rect, .radius = radius, .color = value.color });
        var limited = value;
        limited.radius = radius;
        try self.commands.append(scratch, .{ .border = limited });
    }

    pub fn line(self: *List, scratch: Allocator, value: Line) Allocator.Error!void {
        const still = value.from.x == value.to.x and value.from.y == value.to.y;
        if (still or value.width <= 0 or value.color.a == 0) return;
        try self.commands.append(scratch, .{ .line = value });
    }

    pub fn glyph(self: *List, scratch: Allocator, value: Glyph) (Error || Allocator.Error)!void {
        try checked(value.bounds);
        if (value.bounds.isEmpty() or value.color.a == 0) return;
        try self.commands.append(scratch, .{ .glyph = value });
    }

    pub fn image(self: *List, scratch: Allocator, value: Image) (Error || Allocator.Error)!void {
        try checked(value.dest);
        if (value.dest.isEmpty()) return;
        try self.commands.append(scratch, .{ .image = value });
    }

    /// Intersects the clip open; an empty one hides everything inside.
    pub fn pushClip(self: *List, scratch: Allocator, rect: Rect) (Error || Allocator.Error)!void {
        try checked(rect);
        if (self.depth >= max_depth) return error.ClipTooDeep;
        try self.commands.append(scratch, .{ .push_clip = rect });
        self.depth += 1;
    }

    pub fn popClip(self: *List, scratch: Allocator) (Error || Allocator.Error)!void {
        if (self.depth == 0) return error.UnbalancedClip;
        try self.commands.append(scratch, .pop_clip);
        self.depth -= 1;
    }

    /// The commands, with every clip closed.
    pub fn finish(self: *const List) Error![]const Command {
        if (self.depth != 0) return error.UnbalancedClip;
        return self.commands.items;
    }
};

/// Half the shorter side, as far as a `u16` goes.
fn halfSide(rect: Rect) u16 {
    return @intCast(std.math.clamp(@divFloor(@min(rect.w, rect.h), 2), 0, std.math.maxInt(u16)));
}

/// Fails when the far edges don't fit an `i32`.
fn checked(rect: Rect) error{Overflow}!void {
    _ = try std.math.add(i32, rect.x, rect.w);
    _ = try std.math.add(i32, rect.y, rect.h);
}
