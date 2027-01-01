//! The types of `screens/dialog/entry_form`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const entry_form = @import("infrastructure/ui/screens/dialog/entry_form/entry_form.zig");
const waits = @import("infrastructure/ui/screens/wait.zig");
const dropdowns = @import("infrastructure/ui/widgets.zig").dropdown;
const editors = @import("infrastructure/ui/widgets.zig").editor;

/// The accounts that may be a side, in the order of the chart, and their names as options of the lists.
pub const Offered = struct { ids: []const Id, options: []const dropdowns.Option };

/// The dialog between frames, with the new entry as typed; `sides` are the lists of `from` and `to`.
pub const Entry = struct {
    open: bool = false,
    /// Of the entry being written, made as the dialog opens: sent again after an answer that was lost, it is the same.
    id: Id = @splat(0),
    /// The date as typed, `d/m/aaaa`.
    day: editors.Editor,
    description: editors.Editor,
    /// How many installments, as typed: 1 for none.
    installments: editors.Editor,
    cents: i64 = 0,
    /// Where the value leaves and where it goes.
    from: ?Id = null,
    to: ?Id = null,
    sides: [2]dropdowns.Dropdown,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

    pub const init = entry_form.init;
    pub const deinit = entry_form.deinit;
    pub const create = entry_form.create;
    pub const build = entry_form.build;
};
