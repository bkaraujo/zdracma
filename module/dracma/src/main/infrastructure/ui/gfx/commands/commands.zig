//! The functions of `gfx/commands`; the types name the ones that are their methods.
const std = @import("std");

const types = @import("infrastructure/ui/gfx/commands/types.zig");
const Command = types.Command;
const Fixed = types.Fixed;
const Line = types.Line;
const Rect = types.Rect;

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
    if (x1 <= x0 or y1 <= y0) return Rect.empty;
    return .{ .x = @intCast(x0), .y = @intCast(y0), .w = @intCast(x1 - x0), .h = @intCast(y1 - y0) };
}

/// Empty when they don't overlap: touching edges don't.
pub fn intersect(a: Rect, b: Rect) Rect {
    if (a.isEmpty() or b.isEmpty()) return Rect.empty;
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

/// Half the shorter side, as far as a `u16` goes.
pub fn halfSide(rect: Rect) u16 {
    return @intCast(std.math.clamp(@divFloor(@min(rect.w, rect.h), 2), 0, std.math.maxInt(u16)));
}

/// Fails when the far edges don't fit an `i32`.
pub fn checked(rect: Rect) error{Overflow}!void {
    _ = try std.math.add(i32, rect.x, rect.w);
    _ = try std.math.add(i32, rect.y, rect.h);
}
