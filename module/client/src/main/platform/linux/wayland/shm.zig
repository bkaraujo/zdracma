//! The pixels the client draws in and the compositor shows: one shared memory file (`memfd`) mapped here and sent as a
//! `wl_shm_pool`, with two `wl_buffer`s of the window's size in it. One is drawn while the compositor may still read
//! the other; the compositor's `release` frees it again. A new size is a new pool.
const std = @import("std");
const linux = std.os.linux;
const wire = @import("platform/linux/wayland/connection.zig");
const protocol = @import("platform/linux/wayland/protocol.zig");

pub const Error = wire.Error || error{TooLarge};

const page = std.heap.page_size_min;

pub const Buffer = struct { id: u32, busy: bool = false };

pub const Pool = struct {
    /// No pool yet: no buffers, nothing to destroy.
    pub const none: Pool = .{ .fd = -1, .id = 0, .memory = &.{}, .width = 0, .height = 0, .buffers = @splat(.{ .id = 0, .busy = true }) };

    fd: i32,
    id: u32,
    memory: []align(page) u8,
    width: u32,
    height: u32,
    buffers: [2]Buffer,

    /// Two buffers of `width` × `height` pixels (`0xAARRGGBB` premultiplied); `next_id` gives the ids of the new objects.
    pub fn init(connection: *wire.Connection, next_id: *u32, shm: u32, width: u32, height: u32) Error!Pool {
        const half = @as(u64, width) * height * 4;
        if (width == 0 or height == 0 or 2 * half > std.math.maxInt(i32)) return error.TooLarge;
        const size: usize = @intCast(2 * half);
        const fd: i32 = @intCast(try wire.check(linux.memfd_create("dracma-shm", linux.MFD.CLOEXEC)));
        errdefer _ = linux.close(fd);
        _ = try wire.check(linux.ftruncate(fd, @intCast(size)));
        const address = try wire.check(linux.mmap(null, size, .{ .READ = true, .WRITE = true }, .{ .TYPE = .SHARED }, fd, 0));
        const memory = @as([*]align(page) u8, @ptrFromInt(address))[0..size];
        errdefer _ = linux.munmap(memory.ptr, memory.len);
        var self: Pool = .{ .fd = fd, .id = take(next_id), .memory = memory, .width = width, .height = height, .buffers = undefined };
        try connection.request(shm, protocol.shm.create_pool, .{ self.id, wire.Fd{ .fd = fd }, @as(i32, @intCast(size)) });
        for (&self.buffers, 0..) |*buffer, n| {
            buffer.* = .{ .id = take(next_id) };
            const offset: i32 = @intCast(n * half);
            const format: u32 = protocol.shm.argb8888;
            try connection.request(self.id, protocol.shm_pool.create_buffer, .{ buffer.id, offset, i(width), i(height), i(width * 4), format });
        }
        return self;
    }

    /// Destroys the buffers and the pool and lets go of the memory; it is `none` after.
    pub fn destroy(self: *Pool, connection: *wire.Connection) Error!void {
        if (self.width == 0) return;
        defer self.unmap();
        for (self.buffers) |buffer| try connection.request(buffer.id, protocol.buffer.destroy, .{});
        try connection.request(self.id, protocol.shm_pool.destroy, .{});
    }

    /// Lets go of the memory, without telling the compositor (whose connection is closing); it is `none` after.
    pub fn unmap(self: *Pool) void {
        if (self.width == 0) return;
        _ = linux.munmap(self.memory.ptr, self.memory.len);
        _ = linux.close(self.fd);
        self.* = none;
    }

    /// The index of a buffer the compositor is not reading, or null while it reads both.
    pub fn free(self: *const Pool) ?usize {
        for (self.buffers, 0..) |buffer, n| {
            if (!buffer.busy) return n;
        }
        return null;
    }

    /// The pixels of buffer `n`, `width` a row.
    pub fn pixels(self: *const Pool, n: usize) []u32 {
        const half = self.memory.len / 2;
        return @alignCast(std.mem.bytesAsSlice(u32, self.memory[n * half ..][0..half]));
    }

    /// Whether `id` is a buffer of the pool; if so, the compositor is done with it.
    pub fn release(self: *Pool, id: u32) bool {
        for (&self.buffers) |*buffer| {
            if (buffer.id == id) {
                buffer.busy = false;
                return true;
            }
        }
        return false;
    }
};

/// A new object's id.
pub fn take(next_id: *u32) u32 {
    defer next_id.* += 1;
    return next_id.*;
}

fn i(value: u32) i32 {
    return @intCast(value);
}
