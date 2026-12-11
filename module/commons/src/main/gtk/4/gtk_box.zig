//! `GtkBox` of GTK 4: children in a row or a column. The box owns what it holds.

const widget = @import("gtk/4/gtk_widget.zig");

pub const Box = opaque {};

pub extern fn gtk_box_new(orientation: widget.Orientation, spacing: c_int) *Box;
pub extern fn gtk_box_append(box: *Box, child: *widget.Widget) void;
pub extern fn gtk_box_prepend(box: *Box, child: *widget.Widget) void;
pub extern fn gtk_box_remove(box: *Box, child: *widget.Widget) void;
/// `sibling` null puts the child first.
pub extern fn gtk_box_insert_child_after(box: *Box, child: *widget.Widget, sibling: ?*widget.Widget) void;
pub extern fn gtk_box_reorder_child_after(box: *Box, child: *widget.Widget, sibling: ?*widget.Widget) void;
pub extern fn gtk_box_set_spacing(box: *Box, spacing: c_int) void;
pub extern fn gtk_box_get_spacing(box: *Box) c_int;
pub extern fn gtk_box_set_homogeneous(box: *Box, homogeneous: c_int) void;
pub extern fn gtk_box_get_homogeneous(box: *Box) c_int;
