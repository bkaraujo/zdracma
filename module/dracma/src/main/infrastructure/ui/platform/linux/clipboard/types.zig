//! The types of `platform/linux/clipboard`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const std = @import("std");

const clipboards = @import("infrastructure/ui/platform/linux/clipboard/clipboard.zig");

/// The descriptors the clipboard opens, writes and closes: `system.zig` in the program, a fake in the tests.
pub const Files = struct {
    context: *anyopaque,
    closeFn: *const fn (context: *anyopaque, fd: i32) void,
    /// A pipe: the end to read and the end to write.
    pipeFn: *const fn (context: *anyopaque) error{PipeFailed}![2]i32,
    /// All of `bytes` into `fd`, then closes it; a reader that went away is not an error.
    writeFn: *const fn (context: *anyopaque, fd: i32, bytes: []const u8) void,

    pub const close = clipboards.close;
};

/// An offer of the compositor, and the best type of text it has (an index of `protocol.text_types`).
const Offer = struct { id: u32 = 0, kind: ?usize = null };

/// The clipboard of the session; `source` is the `wl_data_source` of what the app copied, 0 for none.
pub const Clipboard = struct {
    /// What the app copied, while its source is the selection.
    own: std.ArrayList(u8) = .empty,
    source: u32 = 0,
    /// The offer described last, and the one that is the selection.
    offer: Offer = .{},
    selection: Offer = .{},
    /// The end of the pipe being read for a paste, and what came from it.
    reading: ?i32 = null,
    pasted: std.ArrayList(u8) = .empty,
    /// When the paste being read is given up, if nothing else comes of it: null until the first `tick` after.
    until: ?i64 = null,
    /// The time the driver last said.
    now: i64 = 0,
};
