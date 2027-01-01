//! The types of `platform/linux/xcursor`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const xcursor = @import("infrastructure/ui/platform/linux/xcursor/xcursor.zig");

/// What the environment says: `XCURSOR_PATH`, `XCURSOR_THEME`, `XCURSOR_SIZE`, `XDG_DATA_HOME` and `HOME`.
pub const Settings = struct {
    path: ?[]const u8 = null,
    theme: ?[]const u8 = null,
    size: u32 = 24,
    data_home: ?[]const u8 = null,
    home: ?[]const u8 = null,
};

/// The whole file at `path` in `a`, null when it cannot be read.
pub const Reader = struct {
    context: *anyopaque,
    readFn: *const fn (context: *anyopaque, a: Allocator, path: []const u8) ?[]u8,
};

/// The pointer's images from the system's themes, as the `cursors.Source` of the session; `source` points to it.
pub const Themes = struct {
    gpa: Allocator,
    /// The images found, until the end.
    arena: std.heap.ArenaAllocator,
    settings: Settings,
    reader: Reader,

    pub const init = xcursor.init;
    pub const deinit = xcursor.deinit;
    pub const source = xcursor.source;
    pub const find = xcursor.find;
};
