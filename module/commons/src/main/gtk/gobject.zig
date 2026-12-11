//! The slice of GLib and GObject the GTK binding and the client use, declared by hand: `@cImport` is gone from Zig 0.17.
//! Layouts follow `gobject/gobject.h` and `gobject/gtype.h` of GLib 2 on 64-bit targets. Only the client and `commons/gtk`
//! may import it (see `layer` in `build.conf`).

pub const GType = usize;
pub const GDestroy = ?*const fn (?*anyopaque) callconv(.c) void;

pub const GTypeClass = extern struct { g_type: GType };
pub const GTypeInstance = extern struct { g_class: ?*GTypeClass };
pub const GObject = extern struct { g_type_instance: GTypeInstance, ref_count: c_uint, qdata: ?*anyopaque };

/// A handler of a signal: GObject calls it with the arguments of the signal, then the user data.
pub const GSignalHandler = *const fn () callconv(.c) void;
pub const GError = extern struct { domain: u32, code: c_int, message: [*:0]const u8 };
pub const GBytes = opaque {};

pub extern fn g_object_ref(object: ?*anyopaque) ?*anyopaque;
pub extern fn g_object_unref(object: ?*anyopaque) void;

/// Connects `handler` to `signal` of `instance`; returns the id for `g_signal_handler_disconnect`.
/// `destroy` frees `data` when the handler goes away.
pub extern fn g_signal_connect_data(
    instance: *anyopaque,
    detailed_signal: [*:0]const u8,
    handler: GSignalHandler,
    data: ?*anyopaque,
    destroy: GDestroy,
    flags: c_uint,
) c_ulong;
pub extern fn g_signal_handler_disconnect(instance: *anyopaque, handler_id: c_ulong) void;

pub extern fn g_error_free(err: *GError) void;
pub extern fn g_bytes_new(data: [*]const u8, size: usize) *GBytes;
pub extern fn g_bytes_unref(bytes: *GBytes) void;
