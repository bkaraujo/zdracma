//! The functions of `platform/linux/protocol`; the types name the ones that are their methods.
const types = @import("infrastructure/ui/platform/linux/protocol/types.zig");
const Interface = types.Interface;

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
        .data_device_manager => "wl_data_device_manager",
        .cursor_shape_manager => "wp_cursor_shape_manager_v1",
        .output => "wl_output",
        else => null,
    };
}

/// The version asked of the compositor, or less if it has less.
pub fn version(self: Interface) u32 {
    return switch (self) {
        .compositor => 6,
        .seat => 5,
        .wm_base => 5,
        .data_device_manager => 3,
        .output => 2,
        else => 1,
    };
}

pub const display_error: u16 = 0;
pub const display_delete_id: u16 = 1;

/// `wl_registry`: the request that binds a global, then the events that announce one and take it away.
pub const registry_bind: u16 = 0;
pub const registry_global: u16 = 0;
pub const registry_global_remove: u16 = 1;

/// The event of `wl_callback`; the only one asked for, a `sync`, says the registry told all it has.
pub const callback_done: u16 = 0;

/// Request of `wl_compositor`: a surface, for the window or for the pointer's image.
pub const compositor_create_surface: u16 = 0;

/// Request of `wl_shm`: a pool over shared memory, by its descriptor.
pub const shm_create_pool: u16 = 0;
/// The format of every buffer: `0xAARRGGBB`, premultiplied, as `cpu/surface.zig` draws.
pub const shm_format_argb8888: u32 = 0;

/// Requests of `wl_shm_pool`: a buffer in a part of it, and letting the pool go, which leaves its buffers.
pub const pool_create_buffer: u16 = 0;
pub const pool_destroy: u16 = 1;

/// `wl_buffer`: the request that destroys it, then the event that says the compositor is done with it.
pub const buffer_destroy: u16 = 0;
pub const buffer_release: u16 = 0;
/// Event of `wl_surface`: the whole scale the compositor prefers, used when it has no fractional one.
pub const surface_preferred_buffer_scale: u16 = 2;

/// `wl_seat`: the requests for its devices, then the event that says which it has.
pub const seat_get_pointer: u16 = 0;
pub const seat_get_keyboard: u16 = 1;
pub const seat_capabilities: u16 = 0;
/// The bits of `seat_capabilities`.
pub const seat_pointer: u32 = 1;
pub const seat_keyboard: u32 = 2;
/// From this version of the seat, the pointer groups its events in frames.
pub const seat_frames: u32 = 5;
/// From this version of the seat, its devices are let go by a request.
pub const seat_release: u32 = 3;
/// Requests of `wl_pointer`: its image, and letting it go.
pub const pointer_set_cursor: u16 = 0;
pub const pointer_release: u16 = 1;
/// The state of the `button` event for a button pressed.
pub const button_pressed: u32 = 1;
/// `BTN_LEFT`, `BTN_RIGHT` and `BTN_MIDDLE` of the Linux input codes.
pub const button_left: u32 = 0x110;
pub const button_right: u32 = 0x111;
pub const button_middle: u32 = 0x112;
/// `wl_pointer.axis`: 0 is up and down, 1 left and right.
pub const axis_horizontal: u32 = 1;
/// Request of `wl_keyboard`: letting it go.
pub const keyboard_release: u16 = 0;
/// The only format of the `keymap` event that is read.
pub const keymap_xkb_v1: u32 = 1;
/// The state of the `key` event for a key pressed.
pub const key_pressed: u32 = 1;

/// Requests of `wl_data_device_manager`: a source for what is copied, and the device of a seat.
pub const data_device_manager_create_source: u16 = 0;
pub const data_device_manager_get_device: u16 = 1;

/// Requests of `wl_data_source`: a type it is offered in, and letting it go.
pub const data_source_offer: u16 = 0;
pub const data_source_destroy: u16 = 1;

/// Request of `wl_data_device`: a source becomes the clipboard.
pub const data_device_set_selection: u16 = 1;

/// `wl_data_offer`: the requests to have it written to a descriptor and to let it go, then the event of a type it has.
pub const data_offer_receive: u16 = 1;
pub const data_offer_destroy: u16 = 2;
pub const data_offer_offer: u16 = 0;

/// The types of text the clipboard is offered and asked in, the best first.
pub const text_types = [_][]const u8{ "text/plain;charset=utf-8", "UTF8_STRING", "text/plain" };

/// Ids from here up are made by the compositor (`data_offer`).
pub const server_ids: u32 = 0xFF000000;

/// `xdg_wm_base`: the request that makes a surface a window, and the `pong` that answers the event `ping`.
pub const wm_base_get_xdg_surface: u16 = 2;
pub const wm_base_pong: u16 = 3;
pub const wm_base_ping: u16 = 0;

/// `xdg_surface`: its requests, then the event `configure`, which `ack_configure` answers with its serial.
pub const xdg_surface_get_toplevel: u16 = 1;
pub const xdg_surface_set_window_geometry: u16 = 3;
pub const xdg_surface_ack_configure: u16 = 4;
pub const xdg_surface_configure: u16 = 0;
/// Events of `xdg_toplevel`: the size and the states to take, and the window asked to close.
pub const toplevel_configure: u16 = 0;
pub const toplevel_close: u16 = 1;

/// xdg-decoration: the request for a toplevel's, the one that asks for a mode, then the event with the mode it has.
pub const decoration_manager_get: u16 = 1;
pub const decoration_set_mode: u16 = 1;
pub const decoration_configure: u16 = 0;
/// The modes: who draws the title bar, the client or the compositor.
pub const decoration_client_side: u32 = 1;
pub const decoration_server_side: u32 = 2;

/// `wp_viewporter`: the request for a surface's viewport, and the viewport's own, the size shown in logical pixels.
pub const viewporter_get_viewport: u16 = 1;
pub const viewport_set_destination: u16 = 2;

/// Fractional scale: the request for a surface's, then its event, the scale the compositor prefers, in 1/120.
pub const scale_manager_get: u16 = 1;
pub const scale_preferred: u16 = 0;
pub const output_mode_current: u32 = 1;

/// `wp_cursor_shape_v1`: the request for a pointer's device, then the device's: letting it go, and setting the shape.
pub const cursor_shape_manager_get_pointer: u16 = 1;
pub const cursor_shape_device_destroy: u16 = 0;
pub const cursor_shape_device_set_shape: u16 = 1;
