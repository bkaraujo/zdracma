//! Draws a list of commands into a surface, only inside the dirty rectangles: each one is cleared with the background
//! and every command that touches it is drawn again, in order, inside the clips. Allocates nothing.
//! What an opaque rectangle drawn later hides whole (the screen under a drawer) is not drawn.
//!
//! The interface of `gfx/cpu/render/`, read as `gfx.cpu.render`.
const render_of = @import("infrastructure/ui/gfx/cpu/render/render.zig");
pub const render = render_of.render;
const types = @import("infrastructure/ui/gfx/cpu/render/types.zig");
pub const Sources = types.Sources;
