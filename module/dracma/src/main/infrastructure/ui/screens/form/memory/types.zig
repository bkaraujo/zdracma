//! The types of `screens/form/memory`. The functions are in `memory.zig`; a type names the ones that are its methods.
const overview = @import("application/reporting.zig").overview;
const removals = @import("infrastructure/ui/screens/dialog/entry_removal.zig");
const drawers = @import("infrastructure/ui/screens/dialog/statement_drawer.zig");
const memory = @import("infrastructure/ui/screens/form/memory/memory.zig");
const lists = @import("infrastructure/ui/widgets.zig").list;

/// One figure of the memory; `strong` for the value it comes to.
pub const Line = struct { label: []const u8, value: []const u8, strong: bool = false };

/// What a memory shows.
pub const View = struct { title: []const u8, lines: []const Line, entries: []const overview.Entry };

/// What the panel of detail keeps: how far its list is scrolled, and the drawer of the transaction clicked in it.
pub const Listed = struct {
    scroll: lists.Scroll = .{},
    drawer: drawers.Drawer,
    removal: removals.Removal = .{},

    pub const init = memory.init;
    pub const deinit = memory.deinit;
    pub const wake = memory.wake;
    pub const overlays = memory.overlays;
};
