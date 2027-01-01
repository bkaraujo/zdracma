//! What the window draws, as commands, and how they become pixels: `commands`, the list; `font`, `layout` and `measure`, the
//! text; `icons`, `images` and `glyphs`; `damage`, what changed between two frames; `cpu`, the renderer, only for the
//! platforms.
//!
//! The public API of `ui/gfx`: the files of `infrastructure/ui/gfx/` are private, and the build refuses them to the
//! rest of the code (`layer`).
pub const commands = @import("infrastructure/ui/gfx/commands.zig");
pub const cpu = @import("infrastructure/ui/gfx/cpu.zig");
pub const damage = @import("infrastructure/ui/gfx/damage.zig");
pub const embedded = @import("infrastructure/ui/gfx/font/embedded.zig");
pub const font = @import("infrastructure/ui/gfx/font/font.zig");
pub const glyphs = @import("infrastructure/ui/gfx/glyphs.zig");
pub const icons = @import("infrastructure/ui/gfx/icons.zig");
pub const images = @import("infrastructure/ui/gfx/images.zig");
pub const layout = @import("infrastructure/ui/gfx/text/layout.zig");
pub const measure = @import("infrastructure/ui/gfx/text/measure.zig");
