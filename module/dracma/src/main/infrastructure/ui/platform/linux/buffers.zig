//! The shared memory the window is drawn in: two buffers of one pool, so that the compositor can hold one while the
//! other is drawn. The memory itself comes from a `ShmSource` (a file in memory, mapped); what this does is the
//! protocol with it and which buffer is free. A buffer is busy from the commit that shows it to its `release`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const surfaces = @import("infrastructure/ui/gfx/cpu/surface.zig");
const objects = @import("infrastructure/ui/platform/linux/objects.zig");
const protocol = @import("infrastructure/ui/platform/linux/protocol.zig");
const wire = @import("infrastructure/ui/platform/linux/wire.zig");

/// Of `0xAARRGGBB`, the pixel of a `Surface`.
pub const bytes_per_pixel = 4;
/// Buffers in the pool: one for the compositor to hold while the other is drawn.
const count = 2;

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

    /// Drops the buffers, if any, and makes two of `width` × `height`.
    pub fn resize(self: *Buffers, link: Link, width: u32, height: u32) !void {
        try self.releaseAll(link.out);
        const each = @as(usize, width) * height;
        const total = each * count * bytes_per_pixel;
        const mapping = try self.source.createFn(self.source.context, total);
        errdefer self.source.destroyFn(self.source.context, mapping.pixels);
        const pool = try link.objects.create(.pool);
        errdefer link.objects.remove(pool);
        try link.out.send(link.shm, protocol.shm_create_pool, .{ pool, wire.Fd{ .fd = mapping.fd }, @as(i32, @intCast(total)) });
        for (&self.slots, 0..) |*slot, index| {
            const id = try link.objects.create(.buffer);
            errdefer link.objects.remove(id);
            slot.id = id;
            const offset: i32 = @intCast(index * each * bytes_per_pixel);
            const size: [3]i32 = .{ @intCast(width), @intCast(height), @intCast(width * bytes_per_pixel) };
            try link.out.send(pool, protocol.pool_create_buffer, .{ id, offset, size[0], size[1], size[2], protocol.shm_format_argb8888 });
        }
        try link.out.send(pool, protocol.pool_destroy, .{});
        self.pixels = mapping.pixels;
        self.width = width;
        self.height = height;
    }

    /// Unmaps the memory, then destroys the buffers. The ids are forgotten when the server says so.
    fn releaseAll(self: *Buffers, out: *wire.Outbox) !void {
        const old = self.slots;
        if (self.pixels.len != 0) self.source.destroyFn(self.source.context, self.pixels);
        self.pixels = &.{};
        self.slots = @splat(.{});
        self.last = null;
        for (old) |slot| {
            if (slot.id != 0) try out.send(slot.id, protocol.buffer_destroy, .{});
        }
    }

    /// The memory is unmapped even if the requests cannot be written.
    pub fn deinit(self: *Buffers, out: *wire.Outbox) void {
        self.releaseAll(out) catch {};
    }

    /// The compositor is done with buffer `id`; false when it is not one of these.
    pub fn released(self: *Buffers, id: u32) bool {
        for (&self.slots) |*slot| {
            if (slot.id == id and id != 0) {
                slot.busy = false;
                return true;
            }
        }
        return false;
    }

    /// A free buffer with the frame on the screen in it (copied from the other one if it is not that one); null when
    /// there is no memory or the compositor holds both.
    pub fn acquire(self: *Buffers) ?Target {
        if (self.pixels.len == 0) return null;
        const slot = self.free() orelse return null;
        const each = @as(usize, self.width) * self.height;
        const mine = self.pixels[slot * each ..][0..each];
        if (self.last) |onscreen| {
            if (onscreen != slot) @memcpy(mine, self.pixels[@as(usize, onscreen) * each ..][0..each]);
        }
        const surface: surfaces.Surface = .{ .pixels = mine, .width = self.width, .height = self.height, .stride = self.width };
        return .{ .surface = surface, .buffer = self.slots[slot].id, .slot = slot, .fresh = self.last == null };
    }

    /// The one with the frame on the screen if it is free, so that nothing is copied.
    fn free(self: *const Buffers) ?u8 {
        if (self.last) |onscreen| {
            if (!self.slots[onscreen].busy) return onscreen;
        }
        for (self.slots, 0..) |slot, index| {
            if (!slot.busy) return @intCast(index);
        }
        return null;
    }

    /// `target` was committed.
    pub fn shown(self: *Buffers, target: Target) void {
        self.slots[target.slot].busy = true;
        self.last = target.slot;
    }
};
