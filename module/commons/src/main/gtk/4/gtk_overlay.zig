//! `GtkOverlay` of GTK 4: widgets stacked over one main child.

const widget = @import("gtk/4/gtk_widget.zig");

pub const Overlay = opaque {};

pub extern fn gtk_overlay_new() *Overlay;
pub extern fn gtk_overlay_set_child(overlay: *Overlay, child: ?*widget.Widget) void;
pub extern fn gtk_overlay_get_child(overlay: *Overlay) ?*widget.Widget;
pub extern fn gtk_overlay_add_overlay(overlay: *Overlay, child: *widget.Widget) void;
pub extern fn gtk_overlay_remove_overlay(overlay: *Overlay, child: *widget.Widget) void;
pub extern fn gtk_overlay_set_clip_overlay(overlay: *Overlay, child: *widget.Widget, clip_overlay: c_int) void;
pub extern fn gtk_overlay_get_clip_overlay(overlay: *Overlay, child: *widget.Widget) c_int;
pub extern fn gtk_overlay_set_measure_overlay(overlay: *Overlay, child: *widget.Widget, measure: c_int) void;
pub extern fn gtk_overlay_get_measure_overlay(overlay: *Overlay, child: *widget.Widget) c_int;
