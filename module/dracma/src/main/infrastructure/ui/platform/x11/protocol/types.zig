//! The types of `platform/x11/protocol`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const protocol = @import("infrastructure/ui/platform/x11/protocol/protocol.zig");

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

    pub const name = protocol.name;
};
