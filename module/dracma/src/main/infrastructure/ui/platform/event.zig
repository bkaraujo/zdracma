//! What the platform tells the app, in types of its own: no Wayland, no Win32 here, so the app and its tests do not
//! know which system the window is on. Positions are physical pixels of the window, origin at its top left corner.

/// The window's surface changed. Sizes are physical pixels, `scale` is 1/120 (120 is 100%).
pub const Configure = struct {
    width: u32,
    height: u32,
    scale: u16,
    /// The title bar and the outline are the client's to draw.
    client_decoration: bool,
};

/// The keys held with a key or a click.
pub const Modifiers = struct {
    shift: bool = false,
    control: bool = false,
    alt: bool = false,
    super: bool = false,
    caps_lock: bool = false,
};

/// A place in the window, in physical pixels.
pub const Position = struct { x: i32, y: i32 };

/// The buttons the app tells apart; any past the first three is `other`.
pub const MouseButton = enum { left, right, middle, other };

/// A button pressed or released over the app's area, where the pointer is, with the keys held.
pub const Button = struct {
    button: MouseButton,
    pressed: bool,
    x: i32,
    y: i32,
    modifiers: Modifiers,
};

/// A turn of the wheel or a swipe on the touchpad: `dx`, `dy` in physical pixels in 1/64 (positive is right and
/// down, the content moving up); `steps_*` in notches of a wheel, 0 for a touchpad.
pub const Scroll = struct {
    dx: i32 = 0,
    dy: i32 = 0,
    steps_x: i32 = 0,
    steps_y: i32 = 0,
    x: i32 = 0,
    y: i32 = 0,
    modifiers: Modifiers = .{},
};

/// The keys the app tells apart; a letter, a digit or a sign is `character`, with its code point.
pub const Key = enum {
    character,
    backspace,
    tab,
    enter,
    escape,
    delete,
    insert,
    home,
    end,
    page_up,
    page_down,
    left,
    right,
    up,
    down,
    f1,
    f2,
    f3,
    f4,
    f5,
    f6,
    f7,
    f8,
    f9,
    f10,
    f11,
    f12,
    shift,
    control,
    alt,
    super,
    caps_lock,
    menu,
    other,
};

/// A key pressed or released; what it types comes apart, as `Text`.
pub const KeyPress = struct {
    key: Key,
    /// The character of a `character` key, as the layout and the modifiers make it (shift and `a` give `A`); 0 for
    /// the others.
    codepoint: u21 = 0,
    pressed: bool,
    /// Sent again while held, at the rate the system says.
    repeat: bool = false,
    modifiers: Modifiers = .{},
};

/// What a key typed, in UTF-8: a key press can type nothing (a shortcut), one character or a few.
pub const Text = struct {
    bytes: [16]u8 = undefined,
    len: u8 = 0,

    pub fn slice(self: *const Text) []const u8 {
        return self.bytes[0..self.len];
    }
};

/// What happened, one at a time and in order.
pub const Event = union(enum) {
    /// The user, or the system, asked for the window to close.
    close,
    configure: Configure,
    /// The window must be drawn again: it was not when asked because the system still held both buffers, or the
    /// pointer changed what the decoration shows.
    redraw,
    /// The pointer is over the app's area, at this position; also while a button pressed there is held.
    pointer_motion: Position,
    /// The pointer left the app's area (to the title bar, or out of the window).
    pointer_leave,
    button: Button,
    scroll: Scroll,
    /// The window got (true) or lost the keyboard.
    focus: bool,
    key: KeyPress,
    text: Text,
    /// The text of the clipboard the app asked for; empty when it has none. Valid until the app asks again.
    paste: []const u8,
};
