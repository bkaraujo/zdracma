//! The types of `platform/x11/setup`. The functions are in `setup.zig`; a type names the ones that are its methods.
const setups = @import("infrastructure/ui/platform/x11/setup/setup.zig");

/// The server of `DISPLAY` on this machine: its number (`:0` is 0), and the screen.
pub const Address = struct { number: u32, screen: u32 = 0 };

/// What the client works with: the ids it makes, the screen's root window and the visual it draws in.
pub const Setup = struct {
    id_base: u32,
    id_mask: u32,
    /// The longest request, in 4-byte words.
    max_request: u32,
    root: u32,
    visual: u32,
    depth: u8,
    /// The screen's size in pixels and in millimetres.
    pixels: [2]u16,
    millimetres: [2]u16,
    /// The first and the last key code the server has.
    keycodes: [2]u8 = .{ 8, 255 },
};

/// Why the setup did not go through: refused, cut short, a visual the app does not draw in, or no screen.
pub const Error = error{ SetupFailed, SetupTruncated, UnsupportedVisual, NoScreen };

/// A visual as the server lists it: its class (4 is TrueColor) and the mask of each color in a pixel.
pub const Visual = struct { class: u8, red: u32, green: u32, blue: u32 };

/// The ids the client makes: the base with the bits of the mask counted up.
pub const Ids = struct {
    base: u32,
    mask: u32,
    next: u32 = 1,

    pub const make = setups.make;
};
