//! The Linux system calls the window needs, straight from `std.os.linux` (no libc): the Wayland socket, with descriptors
//! sent and received beside the bytes, memory shared through a file in memory, the pipes of the clipboard and the
//! clock. All the decisions are elsewhere.
//!
//! The interface of `platform/linux/system/`, for the rest of `platform/`.
const system = @import("infrastructure/ui/platform/linux/system/system.zig");
pub const createShm = system.createShm;
pub const destroyShm = system.destroyShm;
pub const files = system.files;
pub const max_fds = system.max_fds;
pub const now = system.now;
pub const readPipe = system.readPipe;
pub const reader = system.reader;
const types = @import("infrastructure/ui/platform/linux/system/types.zig");
pub const Connection = types.Connection;
pub const Error = types.Error;
