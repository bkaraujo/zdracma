//! Which display server the Linux client talks to: Wayland where there is one, X11 where there is only an X server.
const std = @import("std");

/// The display servers the client knows how to talk to.
pub const Backend = enum { wayland, x11 };

/// `WAYLAND_DISPLAY` wins; with none, `DISPLAY` says there is an X server; with neither, Wayland's default socket is tried.
pub fn pick(wayland: ?[]const u8, display: ?[]const u8) Backend {
    if (wayland) |name| {
        if (name.len > 0) return .wayland;
    }
    const x = display orelse return .wayland;
    return if (x.len > 0) .x11 else .wayland;
}
