//! The GTK the project uses: today GTK 4, bound by hand in `gtk/gtk4.zig`.
//! Only the client and `commons` may import it (see `layer` in `build.conf`).
//!
//!     const gtk = @import("commons/gtk.zig");
//!     const window = gtk.window.gtk_application_window_new(app);

const gtk4 = @import("gtk/gtk4.zig");

pub const application = gtk4.application;
pub const box = gtk4.box;
pub const button = gtk4.button;
pub const gesture = gtk4.gesture;
pub const grid = gtk4.grid;
pub const image = gtk4.image;
pub const label = gtk4.label;
pub const native = gtk4.native;
pub const overlay = gtk4.overlay;
pub const widget = gtk4.widget;
pub const window = gtk4.window;
