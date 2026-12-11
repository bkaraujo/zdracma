//! `GtkImage` of GTK 4 and the `GdkTexture` it can show.

const gobject = @import("gtk/gobject.zig");

pub const Image = opaque {};
/// A `GdkPaintable`; a `GdkTexture` is one.
pub const Paintable = opaque {};
pub const Texture = opaque {};

pub extern fn gtk_image_new() *Image;
pub extern fn gtk_image_new_from_file(filename: [*:0]const u8) *Image;
pub extern fn gtk_image_new_from_icon_name(icon_name: [*:0]const u8) *Image;
pub extern fn gtk_image_new_from_paintable(paintable: ?*Paintable) *Image;
pub extern fn gtk_image_set_from_file(image: *Image, filename: ?[*:0]const u8) void;
pub extern fn gtk_image_set_from_icon_name(image: *Image, icon_name: ?[*:0]const u8) void;
pub extern fn gtk_image_set_from_paintable(image: *Image, paintable: ?*Paintable) void;
pub extern fn gtk_image_set_pixel_size(image: *Image, pixel_size: c_int) void;
pub extern fn gtk_image_clear(image: *Image) void;

/// Decodes an image file or the bytes of one; null with `error_out` set on failure (free it with `g_error_free`).
pub extern fn gdk_texture_new_from_filename(path: [*:0]const u8, error_out: *?*gobject.GError) ?*Texture;
pub extern fn gdk_texture_new_from_bytes(bytes: *gobject.GBytes, error_out: *?*gobject.GError) ?*Texture;
pub extern fn gdk_texture_get_width(texture: *Texture) c_int;
pub extern fn gdk_texture_get_height(texture: *Texture) c_int;
