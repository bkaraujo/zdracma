// public_functions: 40
//! `GtkWindow` of GTK 4. `GtkApplicationWindow` is a window: both pointers convert with `asWindow`.

const widget = @import("gtk/4/gtk_widget.zig");

pub const Window = opaque {};
pub const ApplicationWindow = opaque {};

/// Any window class seen as `*Window`.
pub fn asWindow(window: anytype) *Window {
    return @ptrCast(window);
}

pub extern fn gtk_window_new() *Window;
pub extern fn gtk_application_window_new(application: *anyopaque) *ApplicationWindow;

pub extern fn gtk_window_set_title(window: *Window, title: ?[*:0]const u8) void;
pub extern fn gtk_window_get_title(window: *Window) ?[*:0]const u8;
pub extern fn gtk_window_set_default_size(window: *Window, width: c_int, height: c_int) void;
pub extern fn gtk_window_get_default_size(window: *Window, width: *c_int, height: *c_int) void;
pub extern fn gtk_window_set_child(window: *Window, child: ?*widget.Widget) void;
pub extern fn gtk_window_get_child(window: *Window) ?*widget.Widget;
pub extern fn gtk_window_set_titlebar(window: *Window, titlebar: ?*widget.Widget) void;
pub extern fn gtk_window_set_icon_name(window: *Window, name: ?[*:0]const u8) void;
pub extern fn gtk_window_set_application(window: *Window, application: ?*anyopaque) void;
pub extern fn gtk_window_get_application(window: *Window) ?*anyopaque;
pub extern fn gtk_window_set_transient_for(window: *Window, parent: ?*Window) void;
pub extern fn gtk_window_set_modal(window: *Window, modal: c_int) void;
pub extern fn gtk_window_set_resizable(window: *Window, resizable: c_int) void;
pub extern fn gtk_window_set_decorated(window: *Window, decorated: c_int) void;
pub extern fn gtk_window_set_hide_on_close(window: *Window, setting: c_int) void;
pub extern fn gtk_window_set_destroy_with_parent(window: *Window, setting: c_int) void;
pub extern fn gtk_window_set_focus(window: *Window, focus: ?*widget.Widget) void;
pub extern fn gtk_window_get_focus(window: *Window) ?*widget.Widget;

pub extern fn gtk_window_present(window: *Window) void;
pub extern fn gtk_window_close(window: *Window) void;
pub extern fn gtk_window_destroy(window: *Window) void;
pub extern fn gtk_window_maximize(window: *Window) void;
pub extern fn gtk_window_unmaximize(window: *Window) void;
pub extern fn gtk_window_minimize(window: *Window) void;
pub extern fn gtk_window_fullscreen(window: *Window) void;
pub extern fn gtk_window_unfullscreen(window: *Window) void;
pub extern fn gtk_window_is_maximized(window: *Window) c_int;
pub extern fn gtk_window_is_fullscreen(window: *Window) c_int;
pub extern fn gtk_window_is_active(window: *Window) c_int;
