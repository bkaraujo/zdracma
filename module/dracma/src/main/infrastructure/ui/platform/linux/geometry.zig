//! The size and state of the window as the compositor last said: in logical pixels, which is what it speaks.
const std = @import("std");

const decoration = @import("infrastructure/ui/platform/linux/decoration.zig");

/// The size of a window the compositor leaves to the client.
pub const default_width = 960;
pub const default_height = 640;

/// Starts at the default size, until the compositor says another.
pub const Geometry = struct {
    width: i32 = default_width,
    height: i32 = default_height,
    /// 1/120.
    scale: u16 = 120,
    maximized: bool = false,
    fullscreen: bool = false,
    active: bool = false,

    /// A `xdg_toplevel.configure`: a zero size is the client's to choose, so it keeps the one it has; `states` is the
    /// array of the message.
    pub fn configure(self: *Geometry, width: i32, height: i32, states: []const u8) error{Malformed}!void {
        if (states.len % 4 != 0) return error.Malformed;
        self.maximized = false;
        self.fullscreen = false;
        self.active = false;
        var at: usize = 0;

        const protocol = @import("infrastructure/ui/platform/linux/protocol.zig");
        while (at < states.len) : (at += 4) {
            const state: protocol.State = @enumFromInt(std.mem.readInt(u32, states[at..][0..4], @import("builtin").cpu.arch.endian()));
            switch (state) {
                .maximized => self.maximized = true,
                .fullscreen => self.fullscreen = true,
                .activated => self.active = true,
                else => {},
            }
        }
        if (width > 0) self.width = width;
        if (height > 0) self.height = height;
    }

    /// Whole window, in physical pixels: the size of its buffers.
    pub fn physical(self: Geometry) [2]u32 {
        return .{ @intCast(@max(decoration.pixels(self.width, self.scale), 1)), @intCast(@max(decoration.pixels(self.height, self.scale), 1)) };
    }

    pub fn frame(self: Geometry) decoration.Frame {
        return .{ .width = self.width, .height = self.height, .maximized = self.maximized, .active = self.active };
    }
};
