//! The types of `platform/linux/system`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const system = @import("infrastructure/ui/platform/linux/system/system.zig");

/// What the socket calls fail with: `Closed` when the compositor hung up, `SystemError` for any errno.
pub const Error = error{ SystemError, Closed, TooManyFds, PathTooLong };

/// The socket to the display server, of Wayland or of X11; whoever opened it closes it.
pub const Connection = struct {
    fd: i32,
    /// The descriptor of the app (`App.woken`), watched along with the socket.
    woken: i32 = -1,

    /// What `wait` found: the socket or `other` readable, a SIGINT or SIGTERM, or the app woken by its descriptor.
    pub const Ready = struct { socket: bool, other: bool, interrupted: bool, woken: bool = false };

    /// What `receive` read: the bytes in the buffer, and the descriptors that came (the caller's to close).
    pub const Received = struct { bytes: usize, fds: []i32 };

    pub const open = system.open;
    pub const close = system.close;
    pub const send = system.send;
    pub const wait = system.wait;
    pub const receive = system.receive;
};
