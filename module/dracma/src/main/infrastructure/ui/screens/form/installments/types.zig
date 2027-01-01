//! The types of `screens/form/installments`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const removals = @import("infrastructure/ui/screens/dialog/entry_removal.zig");
const drawers = @import("infrastructure/ui/screens/dialog/statement_drawer.zig");
const installments_of = @import("infrastructure/ui/screens/form/installments/installments.zig");
const reported = @import("infrastructure/ui/screens/form/reported.zig");
const lists = @import("infrastructure/ui/widgets.zig").list;

/// The state of the screen: its report, how far the table is scrolled, and the drawer of the entry clicked.
pub const Installments = struct {
    scroll: lists.Scroll = .{},
    drawer: drawers.Drawer,
    removal: removals.Removal = .{},
    report: reported.Reported,

    pub const init = installments_of.init;
    pub const deinit = installments_of.deinit;
    pub const wake = installments_of.wake;
    pub const build = installments_of.build;
    pub const overlays = installments_of.overlays;
};
