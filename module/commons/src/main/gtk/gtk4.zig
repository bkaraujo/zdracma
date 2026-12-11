// imports: 11
//! GTK 4 as hand written `extern` declarations: `@cImport` is gone from Zig 0.17.
//! Layouts and values follow the headers of GTK 4 on 64-bit targets. One file per class under `gtk/4/`.
//!
//! Everything runs on the main thread. The parent owns the child (`gtk_box_append`, `gtk_window_set_child`, ...), so a
//! widget needs no reference counting unless it is kept out of a parent (`g_object_ref`, `g_object_unref` of `gtk/gobject.zig`).
//! Signals connect with `g_signal_connect_data` of `gtk/gobject.zig`.

pub const application = @import("gtk/4/gtk_application.zig");
pub const box = @import("gtk/4/gtk_box.zig");
pub const button = @import("gtk/4/gtk_button.zig");
pub const gesture = @import("gtk/4/gtk_gesture.zig");
pub const grid = @import("gtk/4/gtk_grid.zig");
pub const image = @import("gtk/4/gtk_image.zig");
pub const label = @import("gtk/4/gtk_label.zig");
pub const native = @import("gtk/4/gtk_native.zig");
pub const overlay = @import("gtk/4/gtk_overlay.zig");
pub const widget = @import("gtk/4/gtk_widget.zig");
pub const window = @import("gtk/4/gtk_window.zig");
