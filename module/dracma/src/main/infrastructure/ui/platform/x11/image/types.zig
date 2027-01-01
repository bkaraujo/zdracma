//! The types of `platform/x11/image`.
const surfaces = @import("infrastructure/ui/gfx.zig").cpu.surface;

/// MIT-SHM as the server has it: its major opcode and first event (0 when it has none), and whether it is used.
pub const Shm = struct { major: u8 = 0, event: u8 = 0, usable: bool = false };

/// The one buffer of the window and where it is with the server; `width` and `height` in pixels.
pub const Image = struct {
    pixels: []u32 = &.{},
    width: u32 = 0,
    height: u32 = 0,
    /// A frame was drawn in it.
    drawn: bool = false,
    /// The segment of MIT-SHM the server has of this memory, 0 for none.
    segment: u32 = 0,
    /// `ShmPutImage` not yet copied by the server.
    in_flight: u32 = 0,
    /// A frame was asked for while the memory was busy.
    starved: bool = false,
    shm: Shm = .{},
};

/// A buffer to draw in. `fresh`: nothing shown before is in it, so all of it must be drawn.
pub const Target = struct { surface: surfaces.Surface, fresh: bool };
