//! The parts of the X11 core protocol and of MIT-SHM the window uses, declared by hand (no Xlib, no xcb): request
//! opcodes, event codes, masks and the atoms the server defines itself. Numbers are the ones of the protocol's document.

/// Request opcodes of the core protocol.
pub const Request = enum(u8) {
    create_window = 1,
    map_window = 8,
    intern_atom = 16,
    change_property = 18,
    get_property = 20,
    set_selection_owner = 22,
    convert_selection = 24,
    send_event = 25,
    open_font = 45,
    create_gc = 55,
    put_image = 72,
    create_glyph_cursor = 94,
    query_extension = 98,
    get_keyboard_mapping = 101,
    get_modifier_mapping = 119,
};

/// Minor opcodes of MIT-SHM, under the major opcode the server gives the extension.
pub const shm_query_version = 0;
pub const shm_detach = 2;
pub const shm_put_image = 3;
pub const shm_attach_fd = 6;

/// The first byte of what the server sends: an error, a reply, or an event code.
pub const reply_error = 0;
pub const reply = 1;
/// The events with a length, like a reply (`GenericEvent`).
pub const generic_event = 35;
/// The bit of an event code set when another client sent it (`SendEvent`).
pub const sent_bit = 0x80;

/// Event codes of the core protocol, without `sent_bit`: the ones the window handles.
pub const Event = enum(u8) {
    key_press = 2,
    key_release = 3,
    button_press = 4,
    button_release = 5,
    motion_notify = 6,
    enter_notify = 7,
    leave_notify = 8,
    focus_in = 9,
    focus_out = 10,
    expose = 12,
    configure_notify = 22,
    selection_clear = 29,
    selection_request = 30,
    selection_notify = 31,
    client_message = 33,
    mapping_notify = 34,
    _,
};

/// The events the window selects.
pub const event_mask: u32 = key_press_mask | 0x2 | 0x4 | 0x8 | 0x10 | 0x20 | 0x40 | 0x8000 | 0x20000 | 0x200000;
/// `KeyPress` in `event_mask`.
const key_press_mask = 0x1;

/// `CreateWindow` values, by their bit in the value mask (they are written in the order of the bits).
pub const cw_back_pixel = 0x2;
pub const cw_bit_gravity = 0x10;
pub const cw_event_mask = 0x800;
pub const cw_cursor = 0x4000;
/// The value of `cw_bit_gravity`: on a resize the server keeps the pixels at the top left.
pub const gravity_north_west = 1;
/// The class of the window in `CreateWindow`: it is drawn in, and takes events.
pub const window_class_input_output = 1;

/// The format of the images sent: whole pixels, not planes of bits.
pub const format_z_pixmap = 2;
/// The mode of `ChangeProperty`: the new value takes the place of the old one.
pub const property_replace = 0;

/// The atoms the server has from the start.
pub const atom_none = 0;
pub const atom_atom = 4;
pub const atom_cardinal = 6;
pub const atom_resource_manager = 23;
pub const atom_string = 31;
pub const atom_wm_name = 39;
pub const atom_wm_normal_hints = 40;
pub const atom_wm_size_hints = 41;
pub const atom_wm_class = 67;

/// `CurrentTime`, for the requests that take a timestamp.
pub const current_time = 0;

/// The arrow of the cursor font, and its mask (the next glyph).
pub const cursor_font = "cursor";
pub const cursor_left_ptr = 68;

/// The buttons: the wheel is 4 (up) to 7 (right).
pub const button_left = 1;
pub const button_middle = 2;
pub const button_right = 3;
pub const wheel_up = 4;
pub const wheel_right = 7;

/// Bits of the `state` of a key, button or motion event.
pub const state_shift = 0x1;
pub const state_lock = 0x2;
pub const state_control = 0x4;
pub const state_mod1 = 0x8;
pub const state_mod4 = 0x40;

/// `EnterNotify`/`LeaveNotify` mode, and the `detail` of a focus change that is only the pointer's.
pub const crossing_normal = 0;
pub const focus_pointer = 5;
/// `MappingNotify.request`: the modifiers or the keyboard changed (the pointer's buttons are the other one).
pub const mapping_modifier = 0;
pub const mapping_keyboard = 1;
pub const mapping_pointer = 2;

/// The atoms the window asks the server for, by name.
pub const Atom = enum {
    wm_protocols,
    wm_delete_window,
    net_wm_name,
    net_wm_icon,
    utf8_string,
    clipboard,
    targets,
    text,
    text_plain,
    incr,
    paste,

    pub fn name(self: Atom) []const u8 {
        return switch (self) {
            .wm_protocols => "WM_PROTOCOLS",
            .wm_delete_window => "WM_DELETE_WINDOW",
            .net_wm_name => "_NET_WM_NAME",
            .net_wm_icon => "_NET_WM_ICON",
            .utf8_string => "UTF8_STRING",
            .clipboard => "CLIPBOARD",
            .targets => "TARGETS",
            .text => "TEXT",
            .text_plain => "text/plain;charset=utf-8",
            .incr => "INCR",
            .paste => "DRACMA_PASTE",
        };
    }
};
