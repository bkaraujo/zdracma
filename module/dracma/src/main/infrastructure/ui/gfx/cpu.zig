//! The renderer: `render` draws the commands of a frame on a `surface`, in memory. Only the platforms use it; a `ban` line
//! leaves it out for the rest of the interface.
//!
//! The interface of `gfx/cpu/`, read as `gfx.cpu`.
pub const render = @import("infrastructure/ui/gfx/cpu/render.zig");
pub const surface = @import("infrastructure/ui/gfx/cpu/surface.zig");
