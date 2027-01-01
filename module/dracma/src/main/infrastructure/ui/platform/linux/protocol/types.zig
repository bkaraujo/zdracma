//! The types of `platform/linux/protocol`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const protocol = @import("infrastructure/ui/platform/linux/protocol/protocol.zig");

/// What an object id stands for; the session keeps one for each id it created.
pub const Interface = enum {
    display,
    registry,
    callback,
    compositor,
    shm,
    pool,
    buffer,
    surface,
    seat,
    pointer,
    wm_base,
    xdg_surface,
    toplevel,
    decoration_manager,
    decoration,
    viewporter,
    viewport,
    scale_manager,
    scale,
    keyboard,
    data_device_manager,
    data_device,
    data_source,
    data_offer,
    cursor_shape_manager,
    cursor_shape_device,
    cursor_surface,
    output,

    pub const global = protocol.global;
    pub const version = protocol.version;
};

/// `wl_display`, the object of id 1: its requests, then its events, a fatal error and an id the server let go.
pub const Display = enum(u16) { sync, get_registry };

/// Requests of `wl_surface`; what they change is shown at the `commit`.
pub const Surface = enum(u16) {
    destroy,
    attach,
    damage,
    frame,
    set_opaque_region,
    set_input_region,
    commit,
    set_buffer_transform,
    set_buffer_scale,
    damage_buffer,
};

/// Events of `wl_pointer`, up to the last one read.
pub const Pointer = enum(u16) { enter, leave, motion, button, axis, frame, axis_source, axis_stop, axis_discrete, _ };

/// Events of `wl_keyboard`.
pub const Keyboard = enum(u16) { keymap, enter, leave, key, modifiers, repeat_info, _ };

/// Events of `wl_data_source`: `send` asks for the text, `cancelled` says it is the clipboard no more.
pub const DataSource = enum(u16) { target, send, cancelled, _ };

/// Events of `wl_data_device`: an offer made, what is dragged over the window, and the offer that is the clipboard.
pub const DataDevice = enum(u16) { data_offer, enter, leave, motion, drop, selection, _ };

/// Requests of `xdg_toplevel`, the window.
pub const Toplevel = enum(u16) {
    destroy,
    set_parent,
    set_title,
    set_app_id,
    show_window_menu,
    move,
    resize,
    set_max_size,
    set_min_size,
    set_maximized,
    unset_maximized,
    set_fullscreen,
    unset_fullscreen,
    set_minimized,
};

/// The `states` array of `xdg_toplevel.configure`: one `u32` each.
pub const State = enum(u32) { maximized = 1, fullscreen = 2, resizing = 3, activated = 4, _ };

/// `wl_output`: its events, and the flag of the mode it is in.
pub const Output = enum(u16) { geometry, mode, done, scale, _ };
