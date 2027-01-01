//! The types of `screens/form/conflicts`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const discards = @import("infrastructure/ui/screens/dialog/conflict_discard.zig");
const conflicts = @import("infrastructure/ui/screens/form/conflicts/conflicts.zig");
const lists = @import("infrastructure/ui/widgets.zig").list;

/// The screen between frames: `chosen` is the held transaction the foot acts on.
pub const Conflicts = struct {
    chosen: ?Id = null,
    discard: discards.Discard = .{},
    said: contexts.Note = .{},
    scroll: lists.Scroll = .{},

    pub const build = conflicts.build;
    pub const overlays = conflicts.overlays;
};
