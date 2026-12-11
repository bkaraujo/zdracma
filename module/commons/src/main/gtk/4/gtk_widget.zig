// public_functions: 40
//! `GtkWidget` of GTK 4, declared by hand: the base of everything on screen.
//! A `gboolean` is a `c_int`. Pointers to other widget classes convert with `asWidget`.

const gesture = @import("gtk/4/gtk_gesture.zig");

pub const Widget = opaque {};

pub const Align = enum(c_int) { fill, start, end, center, baseline_fill };
pub const Orientation = enum(c_int) { horizontal, vertical };
pub const Overflow = enum(c_int) { visible, hidden };

/// A widget class seen as `*Widget`: every GTK widget is one.
pub fn asWidget(widget: anytype) *Widget {
    return @ptrCast(widget);
}

pub extern fn gtk_widget_set_visible(widget: *Widget, visible: c_int) void;
pub extern fn gtk_widget_get_visible(widget: *Widget) c_int;
pub extern fn gtk_widget_set_sensitive(widget: *Widget, sensitive: c_int) void;
pub extern fn gtk_widget_get_sensitive(widget: *Widget) c_int;
pub extern fn gtk_widget_set_hexpand(widget: *Widget, expand: c_int) void;
pub extern fn gtk_widget_set_vexpand(widget: *Widget, expand: c_int) void;
pub extern fn gtk_widget_set_halign(widget: *Widget, alignment: Align) void;
pub extern fn gtk_widget_set_valign(widget: *Widget, alignment: Align) void;
pub extern fn gtk_widget_set_margin_start(widget: *Widget, margin: c_int) void;
pub extern fn gtk_widget_set_margin_end(widget: *Widget, margin: c_int) void;
pub extern fn gtk_widget_set_margin_top(widget: *Widget, margin: c_int) void;
pub extern fn gtk_widget_set_margin_bottom(widget: *Widget, margin: c_int) void;
pub extern fn gtk_widget_set_size_request(widget: *Widget, width: c_int, height: c_int) void;
pub extern fn gtk_widget_get_width(widget: *Widget) c_int;
pub extern fn gtk_widget_get_height(widget: *Widget) c_int;
pub extern fn gtk_widget_set_name(widget: *Widget, name: [*:0]const u8) void;
pub extern fn gtk_widget_set_tooltip_text(widget: *Widget, text: ?[*:0]const u8) void;
pub extern fn gtk_widget_set_opacity(widget: *Widget, opacity: f64) void;
pub extern fn gtk_widget_set_overflow(widget: *Widget, overflow: Overflow) void;
pub extern fn gtk_widget_set_focusable(widget: *Widget, focusable: c_int) void;
pub extern fn gtk_widget_set_cursor_from_name(widget: *Widget, name: ?[*:0]const u8) void;
pub extern fn gtk_widget_grab_focus(widget: *Widget) c_int;
pub extern fn gtk_widget_queue_draw(widget: *Widget) void;
pub extern fn gtk_widget_unparent(widget: *Widget) void;
pub extern fn gtk_widget_get_parent(widget: *Widget) ?*Widget;
pub extern fn gtk_widget_get_first_child(widget: *Widget) ?*Widget;
pub extern fn gtk_widget_get_next_sibling(widget: *Widget) ?*Widget;
pub extern fn gtk_widget_get_root(widget: *Widget) ?*anyopaque;
pub extern fn gtk_widget_get_native(widget: *Widget) ?*anyopaque;
pub extern fn gtk_widget_add_css_class(widget: *Widget, css_class: [*:0]const u8) void;
pub extern fn gtk_widget_remove_css_class(widget: *Widget, css_class: [*:0]const u8) void;
pub extern fn gtk_widget_has_css_class(widget: *Widget, css_class: [*:0]const u8) c_int;
pub extern fn gtk_widget_add_controller(widget: *Widget, controller: *gesture.EventController) void;
pub extern fn gtk_widget_remove_controller(widget: *Widget, controller: *gesture.EventController) void;
