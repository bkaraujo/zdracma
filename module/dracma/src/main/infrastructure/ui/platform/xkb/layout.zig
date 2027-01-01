//! The keyboard layout of the system, read in Zig with no library: the `keyboard.Keymap` of the Wayland window (the
//! compositor's text, `text.zig`) and the `Layout` of the X11 one (the server's tables, `core.zig`), with the
//! modifiers the system says and the Compose table of the locale (`compose.zig`). Each keymap read replaces the
//! last; the Compose table is read once, at the start.
//!
//! The interface of `platform/xkb/layout/`, for the rest of `platform/`.
const layout = @import("infrastructure/ui/platform/xkb/layout/layout.zig");
pub const composeTable = layout.composeTable;
pub const environmentSettings = layout.environmentSettings;
pub const system_dir = layout.system_dir;
const types = @import("infrastructure/ui/platform/xkb/layout/types.zig");
pub const Layout = types.Layout;
pub const Settings = types.Settings;
