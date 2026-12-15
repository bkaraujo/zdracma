//! The Wayland interfaces the client uses, declared by hand (no `wayland-scanner`): for each one, the opcodes of its
//! requests and of its events, from `wayland.xml` and `xdg-shell.xml`. The display is always object 1.
pub const display_id: u32 = 1;

pub const display = struct {
    pub const sync = 0;
    pub const get_registry = 1;
    pub const error_event = 0;
    pub const delete_id = 1;
};

pub const registry = struct {
    pub const bind = 0;
    pub const global = 0;
    pub const global_remove = 1;
};

pub const callback = struct {
    pub const done = 0;
};

pub const compositor = struct {
    pub const create_surface = 0;
};

pub const surface = struct {
    pub const destroy = 0;
    pub const attach = 1;
    pub const commit = 6;
    /// Since version 3.
    pub const set_buffer_scale = 8;
    /// Since version 4.
    pub const damage_buffer = 9;
    pub const enter = 0;
    pub const leave = 1;
    /// Since version 6.
    pub const preferred_buffer_scale = 2;
};

pub const shm = struct {
    pub const create_pool = 0;
    pub const argb8888 = 0;
};

pub const shm_pool = struct {
    pub const create_buffer = 0;
    pub const destroy = 1;
};

pub const buffer = struct {
    pub const destroy = 0;
    pub const release = 0;
};

pub const output = struct {
    /// Since version 2.
    pub const scale = 3;
};

pub const seat = struct {
    pub const get_pointer = 0;
    pub const capabilities = 0;
    pub const has_pointer = 1;
};

pub const pointer = struct {
    pub const enter = 0;
    pub const leave = 1;
    pub const motion = 2;
    pub const button = 3;
    /// `BTN_LEFT` of `linux/input-event-codes.h`.
    pub const left_button = 0x110;
};

pub const wm_base = struct {
    pub const get_xdg_surface = 2;
    pub const pong = 3;
    pub const ping = 0;
};

pub const xdg_surface = struct {
    pub const get_toplevel = 1;
    pub const ack_configure = 4;
    pub const configure = 0;
};

pub const toplevel = struct {
    pub const set_title = 2;
    pub const set_app_id = 3;
    pub const move = 5;
    pub const resize = 6;
    pub const set_maximized = 9;
    pub const unset_maximized = 10;
    pub const set_min_size = 8;
    pub const configure = 0;
    pub const close = 1;
    pub const state_maximized = 1;
    pub const state_fullscreen = 2;
};

/// The edges of `xdg_toplevel.resize`.
pub const Edge = enum(u32) {
    top = 1,
    bottom = 2,
    left = 4,
    top_left = 5,
    bottom_left = 6,
    right = 8,
    top_right = 9,
    bottom_right = 10,
};

/// `cursor-shape-v1` (staging): the system's cursors by name, so the client needs no cursor theme. GNOME 46 and KDE 6
/// have it; without it the cursor over the window is the compositor's choice.
pub const cursor_shape = struct {
    pub const interface = "wp_cursor_shape_manager_v1";
    pub const get_pointer = 1;
    pub const set_shape = 1;
    pub const default = 1;
    pub const e_resize = 18;
    pub const n_resize = 19;
    pub const ne_resize = 20;
    pub const nw_resize = 21;
    pub const s_resize = 22;
    pub const se_resize = 23;
    pub const sw_resize = 24;
    pub const w_resize = 25;
};
