//! `GtkNative` of GTK 4: what has a surface of its own (a window, a popover).

pub const Native = opaque {};
pub const Surface = opaque {};
pub const Renderer = opaque {};

pub extern fn gtk_native_get_surface(native: *Native) ?*Surface;
pub extern fn gtk_native_get_renderer(native: *Native) ?*Renderer;
pub extern fn gtk_native_get_for_surface(surface: *Surface) ?*Native;
pub extern fn gtk_native_get_surface_transform(native: *Native, x: *f64, y: *f64) void;
