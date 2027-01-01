//! The types of `screens/form/prefixes`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const removals = @import("infrastructure/ui/screens/dialog/prefix_removal.zig");
const forms = @import("infrastructure/ui/screens/form/prefix_form.zig");
const prefixes_of = @import("infrastructure/ui/screens/form/prefixes/prefixes.zig");

/// The tab between frames: where the list is, and its dialogs.
pub const Prefixes = struct {
    scroll: @import("infrastructure/ui/widgets.zig").list.Scroll = .{},
    form: forms.Form,
    removal: removals.Removal = .{},

    pub const init = prefixes_of.init;
    pub const deinit = prefixes_of.deinit;
    pub const build = prefixes_of.build;
    pub const overlays = prefixes_of.overlays;
    pub const row = prefixes_of.row;
};
