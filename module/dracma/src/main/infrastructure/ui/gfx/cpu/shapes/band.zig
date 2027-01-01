//! The methods of `Band`.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const types = @import("infrastructure/ui/gfx/cpu/shapes/types.zig");
const Band = types.Band;

pub fn of(value: commands.Line) Band {
    const shapes = @import("infrastructure/ui/gfx/cpu/shapes/shapes.zig");
    const x = shapes.pixels(value.from.x);
    const y = shapes.pixels(value.from.y);
    const dx = shapes.pixels(value.to.x) - x;
    const dy = shapes.pixels(value.to.y) - y;
    const length = @max(@sqrt(dx * dx + dy * dy), 1.0 / 64.0);
    return .{ .x = x, .y = y, .dx = dx / length, .dy = dy / length, .length = length, .width = shapes.pixels(value.width) };
}

/// Across, the half width and half a pixel past the axis, at most the width (a hairline covers in proportion);
/// along, half a pixel past each end.
pub fn at(self: Band, x: f32, y: f32) f32 {
    const along = (x - self.x) * self.dx + (y - self.y) * self.dy;
    const across = @abs((x - self.x) * self.dy - (y - self.y) * self.dx);
    const side = std.math.clamp(@min(self.width / 2 + 0.5 - across, self.width), 0, 1);
    const ends = std.math.clamp(@min(along, self.length - along) + 0.5, 0, 1);
    return side * ends;
}
