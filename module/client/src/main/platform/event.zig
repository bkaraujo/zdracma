//! What the platform tells the app, in types of its own: no Wayland, no Win32 here, so the app and its tests do not
//! know which system the window is on.

/// The window's surface changed. Sizes are physical pixels, `scale` is 1/120 (120 is 100%).
pub const Configure = struct {
    width: u32,
    height: u32,
    scale: u16,
    /// The title bar and the outline are the client's to draw.
    client_decoration: bool,
};

pub const Event = union(enum) {
    /// The user, or the system, asked for the window to close.
    close,
    configure: Configure,
    /// The window must be drawn again: it was not when asked because the system still held both buffers, or the
    /// pointer changed what the decoration shows.
    redraw,
};
