//! The methods of `Ring`.
const types = @import("infrastructure/ui/gfx/cpu/shapes/types.zig");
const Ring = types.Ring;

pub fn at(self: Ring, x: f32, y: f32) f32 {
    return @max(self.outer.at(x, y) - self.inner.at(x, y), 0);
}
