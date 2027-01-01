//! The types of `platform/linux/buffers`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const surfaces = @import("infrastructure/ui/gfx.zig").cpu.surface;
const buffers = @import("infrastructure/ui/platform/linux/buffers/buffers.zig");
const objects = @import("infrastructure/ui/platform/linux/objects.zig");
const wire = @import("infrastructure/ui/platform/linux/wire.zig");

/// Buffers in the pool: one for the compositor to hold while the other is drawn.
pub const count = 2;

/// Memory shared with the compositor: `fd` is handed to it (and closed after the send), `pixels` is this side's view.
pub const Mapping = struct { fd: i32, pixels: []u32 };

/// Where shared memory comes from: `createFn` maps `bytes` of it, `destroyFn` unmaps what it gave.
pub const ShmSource = struct {
    context: *anyopaque,
    createFn: *const fn (context: *anyopaque, bytes: usize) error{ShmFailed}!Mapping,
    destroyFn: *const fn (context: *anyopaque, pixels: []u32) void,
};

/// What the requests of the buffers go through: the ids, the queue of requests and the `wl_shm`.
pub const Link = struct { objects: *objects.Objects, out: *wire.Outbox, shm: u32 };

/// One of the two buffers: its `wl_buffer` (0 is none), and whether the compositor holds it.
const Slot = struct { id: u32 = 0, busy: bool = false };

/// A buffer to draw in. `fresh`: nothing shown before is in it, so all of it must be drawn.
pub const Target = struct { surface: surfaces.Surface, buffer: u32, slot: u8, fresh: bool };

/// The buffers of the window, one after the other in `pixels`; `width` and `height` are of each, in physical pixels.
pub const Buffers = struct {
    source: ShmSource,
    pixels: []u32 = &.{},
    width: u32 = 0,
    height: u32 = 0,
    slots: [count]Slot = @splat(.{}),
    /// The one with the frame on the screen.
    last: ?u8 = null,

    pub const resize = buffers.resize;
    pub const deinit = buffers.deinit;
    pub const released = buffers.released;
    pub const acquire = buffers.acquire;
    pub const shown = buffers.shown;
};
