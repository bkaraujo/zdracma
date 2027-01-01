//! The pointer's image over the window: an arrow over the app and the title bar, a double arrow over each border and
//! corner the window is resized from. With `wp_cursor_shape_v1` (GNOME 48, KDE 6) the compositor draws it from its own
//! theme; without it (GNOME 46 of Ubuntu 24.04) the image comes from the system's cursor theme (`Source`), each shape
//! made once into a buffer and set on a surface of its own. It is set on each `enter`, and whenever the part under the
//! pointer asks for another.
//!
//! The interface of `platform/linux/cursor/`, for the rest of `platform/`.
const cursor_of = @import("infrastructure/ui/platform/linux/cursor/cursor.zig");
pub const attach = cursor_of.attach;
pub const deinit = cursor_of.deinit;
pub const detach = cursor_of.detach;
pub const entered = cursor_of.entered;
pub const of = cursor_of.of;
pub const show = cursor_of.show;
const types = @import("infrastructure/ui/platform/linux/cursor/types.zig");
pub const Cursor = types.Cursor;
pub const Image = types.Image;
pub const Shape = types.Shape;
pub const Source = types.Source;
