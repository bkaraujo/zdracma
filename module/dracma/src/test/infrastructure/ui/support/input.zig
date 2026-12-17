//! The system of the session made up for the tests of the input: descriptors that are only numbers (closed, piped and
//! written are listed) and a keyboard layout of a few keys.
const std = @import("std");

const events = @import("infrastructure/ui/platform/event.zig");
const clipboard = @import("infrastructure/ui/platform/linux/clipboard.zig");
const keyboard = @import("infrastructure/ui/platform/linux/keyboard.zig");
const sessions = @import("infrastructure/ui/platform/linux/session.zig");

/// Linux input codes of the keys the layout knows.
pub const code = struct {
    pub const escape = 1;
    pub const enter = 28;
    pub const a = 30;
    pub const shift = 42;
    pub const unknown = 99;
};

/// The bits of `wl_keyboard.modifiers` the layout reads (the ones of a usual layout).
pub const mask = struct {
    pub const shift = 1;
    pub const lock = 2;
    pub const control = 4;
    pub const alt = 8;
    pub const super = 64;
};

pub const Files = struct {
    closed: std.ArrayList(i32) = .empty,
    /// What was written, and to which descriptor.
    written: std.ArrayList(u8) = .empty,
    written_to: i32 = -1,
    fail_pipe: bool = false,
    pipes: u32 = 0,

    pub fn deinit(self: *Files) void {
        self.closed.deinit(std.testing.allocator);
        self.written.deinit(std.testing.allocator);
    }

    pub fn files(self: *Files) clipboard.Files {
        return .{ .context = self, .closeFn = close, .pipeFn = pipe, .writeFn = write };
    }

    fn close(context: *anyopaque, fd: i32) void {
        const self: *Files = @ptrCast(@alignCast(context));
        self.closed.append(std.testing.allocator, fd) catch @panic("OOM");
    }

    /// The ends are 300 + 2n to read and 301 + 2n to write.
    fn pipe(context: *anyopaque) error{PipeFailed}![2]i32 {
        const self: *Files = @ptrCast(@alignCast(context));
        if (self.fail_pipe) return error.PipeFailed;
        defer self.pipes += 1;
        const first: i32 = @intCast(300 + 2 * self.pipes);
        return .{ first, first + 1 };
    }

    fn write(context: *anyopaque, fd: i32, bytes: []const u8) void {
        const self: *Files = @ptrCast(@alignCast(context));
        self.written_to = fd;
        self.written.appendSlice(std.testing.allocator, bytes) catch @panic("OOM");
        close(context, fd);
    }
};

pub const Layout = struct {
    /// What `load` answers, and the descriptor and size it was given.
    accept: bool = true,
    loaded_fd: i32 = -1,
    loaded_size: u32 = 0,
    shift: bool = false,

    pub fn keymap(self: *Layout) keyboard.Keymap {
        return .{ .context = self, .loadFn = load, .modifiersFn = modifiers, .keyFn = key };
    }

    fn load(context: *anyopaque, fd: i32, size: u32) bool {
        const self: *Layout = @ptrCast(@alignCast(context));
        self.loaded_fd = fd;
        self.loaded_size = size;
        return self.accept;
    }

    fn modifiers(context: *anyopaque, bits: [4]u32) events.Modifiers {
        const self: *Layout = @ptrCast(@alignCast(context));
        const all = bits[0] | bits[1] | bits[2];
        self.shift = all & mask.shift != 0;
        return .{
            .shift = self.shift,
            .control = all & mask.control != 0,
            .alt = all & mask.alt != 0,
            .super = all & mask.super != 0,
            .caps_lock = all & mask.lock != 0,
        };
    }

    fn key(context: *anyopaque, which: u32) keyboard.Translated {
        const self: *Layout = @ptrCast(@alignCast(context));
        return switch (which) {
            code.escape => translated(0xff1b, "\x1b", false),
            code.enter => translated(0xff0d, "\r", true),
            code.a => if (self.shift) translated('A', "A", true) else translated('a', "a", true),
            code.shift => translated(0xffe1, "", false),
            else => .{},
        };
    }

    fn translated(sym: u32, text: []const u8, repeats: bool) keyboard.Translated {
        var result: keyboard.Translated = .{ .sym = sym, .repeats = repeats };
        @memcpy(result.text.bytes[0..text.len], text);
        result.text.len = @intCast(text.len);
        return result;
    }
};

/// The system of a session for the tests: the descriptors of `files`, and the layout when there is one.
pub fn system(files: *Files, layout: ?*Layout) sessions.System {
    var result: sessions.System = .{ .files = files.files() };
    if (layout) |known| result.keymap = known.keymap();
    return result;
}
