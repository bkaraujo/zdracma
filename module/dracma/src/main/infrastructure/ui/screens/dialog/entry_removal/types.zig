//! The types of `screens/dialog/entry_removal`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const entry_removal = @import("infrastructure/ui/screens/dialog/entry_removal/entry_removal.zig");
const waits = @import("infrastructure/ui/screens/wait.zig");

/// The dialog between frames, with the removal it sent while it is on its way.
pub const Removal = struct {
    /// The entry asked to go; null when closed.
    target: ?Id = null,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

    pub const ask = entry_removal.ask;
    pub const open = entry_removal.open;
    pub const build = entry_removal.build;
};
