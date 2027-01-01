//! The memory the window is drawn in and how it reaches the X server. With MIT-SHM 1.2 the memory (a file in memory)
//! is handed to the server once (`ShmAttachFd`) and each frame only says which rectangles to copy from it
//! (`ShmPutImage`); the memory is busy until the server says it copied it (`ShmCompletion`). Without it, or when it
//! fails (another machine's server, a container without shared memory), the pixels go in the requests (`PutImage`),
//! in strips that fit the longest request. One buffer: what the server shows is always also here, so an `Expose` is
//! sent again from it without drawing.
//!
//! The interface of `platform/x11/image/`, for the rest of `platform/`.
const images = @import("infrastructure/ui/platform/x11/image/image.zig");
pub const acquire = images.acquire;
pub const completed = images.completed;
pub const deinit = images.deinit;
pub const expose = images.expose;
pub const failed = images.failed;
pub const put = images.put;
const types = @import("infrastructure/ui/platform/x11/image/types.zig");
pub const Image = types.Image;
pub const Shm = types.Shm;
pub const Target = types.Target;
