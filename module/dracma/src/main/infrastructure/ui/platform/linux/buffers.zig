//! The shared memory the window is drawn in: two buffers of one pool, so that the compositor can hold one while the
//! other is drawn. The memory itself comes from a `ShmSource` (a file in memory, mapped); what this does is the
//! protocol with it and which buffer is free. A buffer is busy from the commit that shows it to its `release`.
//!
//! The interface of `platform/linux/buffers/`, for the rest of `platform/`.
const buffers = @import("infrastructure/ui/platform/linux/buffers/buffers.zig");
pub const bytes_per_pixel = buffers.bytes_per_pixel;
const types = @import("infrastructure/ui/platform/linux/buffers/types.zig");
pub const Buffers = types.Buffers;
pub const Link = types.Link;
pub const Mapping = types.Mapping;
pub const ShmSource = types.ShmSource;
pub const Target = types.Target;
