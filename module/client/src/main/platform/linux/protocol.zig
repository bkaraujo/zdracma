//! The parts of the Wayland protocols the window uses, declared by hand (no wayland-scanner): each interface with the
//! opcodes of its requests and of its events, in the order of the protocol XML. An opcode is the position of the
//! message in the interface, so a message added to the XML at the end does not change the others.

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

    /// The name the registry announces; null for the ones that are not globals.
    pub fn global(self: Interface) ?[]const u8 {
        return switch (self) {
            .compositor => "wl_compositor",
            .shm => "wl_shm",
            .seat => "wl_seat",
            .wm_base => "xdg_wm_base",
            .decoration_manager => "zxdg_decoration_manager_v1",
            .viewporter => "wp_viewporter",
            .scale_manager => "wp_fractional_scale_manager_v1",
            else => null,
        };
    }

    /// The version asked of the compositor, or less if it has less.
    pub fn version(self: Interface) u32 {
        return switch (self) {
            .compositor => 6,
            .seat => 5,
            .wm_base => 5,
            else => 1,
        };
    }
};

pub const Display = enum(u16) { sync, get_registry };
pub const display_error: u16 = 0;
pub const display_delete_id: u16 = 1;

pub const registry_bind: u16 = 0;
pub const registry_global: u16 = 0;
pub const registry_global_remove: u16 = 1;

pub const callback_done: u16 = 0;

pub const compositor_create_surface: u16 = 0;

pub const shm_create_pool: u16 = 0;
pub const shm_format_argb8888: u32 = 0;

pub const pool_create_buffer: u16 = 0;
pub const pool_destroy: u16 = 1;

pub const buffer_destroy: u16 = 0;
pub const buffer_release: u16 = 0;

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
pub const surface_preferred_buffer_scale: u16 = 2;

pub const seat_get_pointer: u16 = 0;
pub const seat_capabilities: u16 = 0;
pub const seat_pointer: u32 = 1;

pub const pointer_enter: u16 = 0;
pub const pointer_leave: u16 = 1;
pub const pointer_motion: u16 = 2;
pub const pointer_button: u16 = 3;
pub const button_pressed: u32 = 1;
/// `BTN_LEFT` of the Linux input codes.
pub const button_left: u32 = 0x110;

pub const wm_base_get_xdg_surface: u16 = 2;
pub const wm_base_pong: u16 = 3;
pub const wm_base_ping: u16 = 0;

pub const xdg_surface_get_toplevel: u16 = 1;
pub const xdg_surface_set_window_geometry: u16 = 3;
pub const xdg_surface_ack_configure: u16 = 4;
pub const xdg_surface_configure: u16 = 0;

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
pub const toplevel_configure: u16 = 0;
pub const toplevel_close: u16 = 1;

/// The `states` array of `xdg_toplevel.configure`: one `u32` each.
pub const State = enum(u32) { maximized = 1, fullscreen = 2, resizing = 3, activated = 4, _ };

pub const decoration_manager_get: u16 = 1;
pub const decoration_set_mode: u16 = 1;
pub const decoration_configure: u16 = 0;
pub const decoration_client_side: u32 = 1;
pub const decoration_server_side: u32 = 2;

pub const viewporter_get_viewport: u16 = 1;
pub const viewport_set_destination: u16 = 2;

pub const scale_manager_get: u16 = 1;
pub const scale_preferred: u16 = 0;
