//! The core of the interface: `ui`, the frame being built; `input`, the events of it; `theme`, its colors and sizes.
//!
//! The public API of `ui/toolkit`: the files of `infrastructure/ui/toolkit/` are private, and the build refuses them to
//! the rest of the code (`layer`).
pub const input = @import("infrastructure/ui/toolkit/input.zig");
pub const theme = @import("infrastructure/ui/toolkit/theme.zig");
pub const ui = @import("infrastructure/ui/toolkit/ui.zig");
