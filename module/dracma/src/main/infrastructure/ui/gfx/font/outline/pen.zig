//! The methods of `Pen`.
const outlines = @import("infrastructure/ui/gfx/font/outline/outline.zig");
const types = @import("infrastructure/ui/gfx/font/outline/types.zig");
const Pen = types.Pen;

pub fn to(self: *Pen, point: [2]f32, on: bool) void {
    if (on) {
        close(self, point);
        return;
    }
    if (self.control) |control| {
        const between = outlines.middle(control, point);
        outlines.quadratic(self.accumulator, self.at, control, between);
        self.at = between;
    }
    self.control = point;
}

/// Ends the current piece, line or quadratic, at `point`, a point on the curve.
pub fn close(self: *Pen, point: [2]f32) void {
    if (self.control) |control| outlines.quadratic(self.accumulator, self.at, control, point) else self.accumulator.segment(self.at, point);
    self.at = point;
    self.control = null;
}
