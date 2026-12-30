//! The functions of `Pen`, which draws the commands of the path data, each cubic cut into quadratics.
const std = @import("std");

const types = @import("icons/outline/types.zig");

pub fn move(self: *types.Pen, to: types.Vec) types.OutlineError!void {
    try self.close();
    self.open = true;
    try add(self, to, true);
}

pub fn line(self: *types.Pen, to: types.Vec) types.OutlineError!void {
    if (!self.open) return error.InvalidPath;
    try add(self, to, true);
}

/// `controls`: the two controls and the end. Each of the `n` pieces of the cubic becomes the quadratic of control
/// `(3 (c1 + c2) - (p0 + p3)) / 4`, which is `√3 / 36 · |p3 - 3 c2 + 3 c1 - p0|` from it at most; cut in `n`, that
/// distance is divided by `n³`.
pub fn cubic(self: *types.Pen, controls: [3]types.Vec) types.OutlineError!void {
    if (!self.open) return error.InvalidPath;
    const curve: [4]types.Vec = .{ self.current, controls[0], controls[1], controls[2] };
    const third = curve[3] - splat(3) * curve[2] + splat(3) * curve[1] - curve[0];
    const distance = @sqrt(3.0) / 36.0 * @sqrt(@reduce(.Add, third * third));
    const pieces: u32 = @intFromFloat(@min(types.max_pieces, @max(1, @ceil(std.math.cbrt(distance / types.tolerance)))));
    const count: f32 = @floatFromInt(pieces);
    const third_step = splat(1 / (3 * count));
    for (0..pieces) |index| {
        // As fractions of `count`, so that the last ends at 1 exactly.
        const from = @as(f32, @floatFromInt(index)) / count;
        const to = @as(f32, @floatFromInt(index + 1)) / count;
        const p0 = at(curve, from);
        const p3 = at(curve, to);
        const c1 = p0 + third_step * slope(curve, from);
        const c2 = p3 - third_step * slope(curve, to);
        try add(self, (splat(3) * (c1 + c2) - (p0 + p3)) / splat(4), false);
        try add(self, p3, true);
    }
}

pub fn close(self: *types.Pen) types.OutlineError!void {
    if (!self.open) return;
    self.open = false;
    try self.into.contour_ends.append(self.gpa, @intCast(self.into.points.items.len - 1));
}

fn add(self: *types.Pen, to: types.Vec, on: bool) types.OutlineError!void {
    try self.into.points.append(self.gpa, .{ .x = to[0], .y = to[1], .on = on });
    if (on) self.current = to;
}

fn splat(value: f32) types.Vec {
    return @splat(value);
}

/// The point of the cubic at `t`.
fn at(curve: [4]types.Vec, t: f32) types.Vec {
    const u = 1 - t;
    return splat(u * u * u) * curve[0] + splat(3 * u * u * t) * curve[1] + splat(3 * u * t * t) * curve[2] + splat(t * t * t) * curve[3];
}

/// The derivative of the cubic at `t`.
fn slope(curve: [4]types.Vec, t: f32) types.Vec {
    const u = 1 - t;
    return splat(3 * u * u) * (curve[1] - curve[0]) + splat(6 * u * t) * (curve[2] - curve[1]) + splat(3 * t * t) * (curve[3] - curve[2]);
}
