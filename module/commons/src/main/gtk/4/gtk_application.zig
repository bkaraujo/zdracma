//! `GtkApplication` of GTK 4 and the `GApplication` loop under it.

const window = @import("gtk/4/gtk_window.zig");

pub const Application = opaque {};

/// `G_APPLICATION_DEFAULT_FLAGS`.
pub const default_flags: c_uint = 0;

pub extern fn gtk_application_new(application_id: ?[*:0]const u8, flags: c_uint) *Application;
pub extern fn gtk_application_add_window(application: *Application, window: *window.Window) void;
pub extern fn gtk_application_get_active_window(application: *Application) ?*window.Window;
/// Runs the main loop until the application quits; returns the exit status.
pub extern fn g_application_run(application: *Application, argc: c_int, argv: ?[*]?[*:0]u8) c_int;
pub extern fn g_application_quit(application: *Application) void;
