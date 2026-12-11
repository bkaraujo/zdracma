//! `GtkButton` and `GtkCheckButton` of GTK 4.
//! Signals, through `g_signal_connect_data` of `gtk/gobject.zig`: `clicked` of the button; `toggled` of the check button.

const widget = @import("gtk/4/gtk_widget.zig");

pub const Button = opaque {};
pub const CheckButton = opaque {};

pub extern fn gtk_button_new() *Button;
pub extern fn gtk_button_new_with_label(label: [*:0]const u8) *Button;
pub extern fn gtk_button_new_from_icon_name(icon_name: [*:0]const u8) *Button;
pub extern fn gtk_button_set_label(button: *Button, label: ?[*:0]const u8) void;
pub extern fn gtk_button_get_label(button: *Button) ?[*:0]const u8;
pub extern fn gtk_button_set_icon_name(button: *Button, icon_name: [*:0]const u8) void;
pub extern fn gtk_button_set_child(button: *Button, child: ?*widget.Widget) void;
pub extern fn gtk_button_get_child(button: *Button) ?*widget.Widget;
pub extern fn gtk_button_set_has_frame(button: *Button, has_frame: c_int) void;

pub extern fn gtk_check_button_new() *CheckButton;
pub extern fn gtk_check_button_new_with_label(label: ?[*:0]const u8) *CheckButton;
pub extern fn gtk_check_button_set_label(button: *CheckButton, label: ?[*:0]const u8) void;
pub extern fn gtk_check_button_get_active(button: *CheckButton) c_int;
pub extern fn gtk_check_button_set_active(button: *CheckButton, setting: c_int) void;
pub extern fn gtk_check_button_set_group(button: *CheckButton, group: ?*CheckButton) void;
