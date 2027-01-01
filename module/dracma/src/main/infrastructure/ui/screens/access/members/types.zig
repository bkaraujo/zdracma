//! The types of `screens/access/members`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const access = @import("application/access.zig");
const Id = @import("domain/shared.zig").id.Id;
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const members_of = @import("infrastructure/ui/screens/access/members/members.zig");
const dropdowns = @import("infrastructure/ui/widgets.zig").dropdown;
const editors = @import("infrastructure/ui/widgets.zig").editor;
const toasts = @import("infrastructure/ui/widgets.zig").toast;

/// What the dialog asks to confirm: a member taken out, the user leaving, or the ledger removed.
/// Leaving carries the user of the session.
pub const Confirm = union(enum) { remove: struct { user: Id, name: gates.Kept(4 * access.name_max) }, leave: Id, delete };

/// What the screen keeps between frames: its fields, the dialog open and what was refused. `login` and `role` are of
/// Convidar; `typed` is the name typed again to remove the ledger.
pub const Membership = struct {
    name: editors.Editor,
    /// The name shown was taken from the ledger open; a new one takes it again.
    named: bool = false,
    login: editors.Editor,
    role: access.Role = .reader,
    list: dropdowns.Dropdown,
    typed: editors.Editor,
    confirm: ?Confirm = null,
    /// How far the screen is scrolled.
    offset: i32 = 0,
    said_name: toasts.Note = .{},
    said_invite: toasts.Note = .{},
    said_confirm: toasts.Note = .{},

    pub const init = members_of.init;
    pub const deinit = members_of.deinit;
    pub const reset = members_of.reset;
};
