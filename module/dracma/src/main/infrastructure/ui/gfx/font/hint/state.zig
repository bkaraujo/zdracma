//! The graphics state of the interpreter and the zones of points it moves.
//!
//! The interface of `gfx/font/hint/state/`, for the rest of `gfx/`.
const state = @import("infrastructure/ui/gfx/font/hint/state/state.zig");
pub const on_curve = state.on_curve;
pub const touched_x = state.touched_x;
pub const touched_y = state.touched_y;
pub const y_axis = state.y_axis;
const types = @import("infrastructure/ui/gfx/font/hint/state/types.zig");
pub const GraphicsState = types.GraphicsState;
pub const Points = types.Points;
pub const Vector = types.Vector;
pub const Zone = types.Zone;
pub const x_axis = types.x_axis;
