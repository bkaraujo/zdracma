//! The damage between two frames: the rectangles where the new list draws differently from the previous one, merged
//! when close. A command is known by the hash of itself and of the clip it is drawn in; the commands of the two lists
//! are paired in order, and what has no pair dirties the pixels it touches.
//!
//! The interface of `gfx/damage/`, read as `gfx.damage`.
const damage = @import("infrastructure/ui/gfx/damage/damage.zig");
pub const diff = damage.diff;
pub const merge = damage.merge;
const types = @import("infrastructure/ui/gfx/damage/types.zig");
pub const Options = types.Options;
