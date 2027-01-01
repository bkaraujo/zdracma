//! The shapes of the backend: rectangle with rounded corners, border and line. Each draws only inside `area`, which
//! the caller has cut to the clip and the surface. Coverage is analytic, per pixel center, in `f32` (no fused
//! multiply-add, so the same in every build).
//!
//! The interface of `gfx/cpu/shapes/`, for the rest of `gfx/`.
const shapes = @import("infrastructure/ui/gfx/cpu/shapes/shapes.zig");
pub const border = shapes.border;
pub const fill = shapes.fill;
pub const line = shapes.line;
const types = @import("infrastructure/ui/gfx/cpu/shapes/types.zig");
pub const Rounded = types.Rounded;
