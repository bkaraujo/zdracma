//! The types of `platform/xkb/layout`. The functions are in `layout.zig`; a type names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const compose = @import("infrastructure/ui/platform/xkb/compose.zig");
const keymaps = @import("infrastructure/ui/platform/xkb/keymap.zig");
const layout = @import("infrastructure/ui/platform/xkb/layout/layout.zig");

/// Where the Compose files are, as the environment says: `XCOMPOSEFILE`, `HOME`, `XLOCALEDIR` and the locales to try
/// (`LC_ALL`, `LC_CTYPE`, `LANG`, then Portuguese and English).
pub const Settings = struct {
    file: ?[]const u8 = null,
    home: ?[]const u8 = null,
    locale_dir: ?[]const u8 = null,
    locales: []const []const u8 = &.{},
};

/// The keyboard of the window: the keymap in use (null until one is read), the state the system last said and the
/// Compose sequence being typed. The driver keeps it: the session points to it.
pub const Layout = struct {
    gpa: Allocator,
    /// The keymap, made anew in it at each load.
    keymap_arena: std.heap.ArenaAllocator,
    compose_arena: std.heap.ArenaAllocator,
    map: ?keymaps.Keymap = null,
    state: keymaps.State = .{},
    compose: compose.State = .{ .table = .{} },

    pub const init = layout.init;
    pub const deinit = layout.deinit;
    pub const keymap = layout.keymap;
    pub const x11 = layout.x11;
    pub const loadText = layout.loadText;
    pub const loadMapping = layout.loadMapping;
};
