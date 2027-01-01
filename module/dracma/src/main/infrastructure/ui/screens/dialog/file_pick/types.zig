//! The types of `screens/dialog/file_pick`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const std = @import("std");

const file_pick = @import("infrastructure/ui/screens/dialog/file_pick/file_pick.zig");
const lists = @import("infrastructure/ui/widgets.zig").list;

/// A folder or a file of the folder shown; the name, with no path, is in the arena of the dialog.
pub const Entry = struct { name: []const u8, folder: bool };

/// The dialog between frames, with the folder shown as it was read; the arena is emptied at each other folder.
pub const FilePick = struct {
    open: bool = false,
    /// What the folder holds and its path.
    arena: std.heap.ArenaAllocator,
    folder: []const u8 = "",
    entries: []const Entry = &.{},
    unreadable: bool = false,
    scroll: lists.Scroll = .{},

    pub const init = file_pick.init;
    pub const deinit = file_pick.deinit;
    pub const show = file_pick.show;
    pub const build = file_pick.build;
};
