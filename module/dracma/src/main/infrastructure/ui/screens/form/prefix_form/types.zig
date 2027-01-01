//! The types of `screens/form/prefix_form`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const prefix_form = @import("infrastructure/ui/screens/form/prefix_form/prefix_form.zig");
const waits = @import("infrastructure/ui/screens/wait.zig");
const dropdowns = @import("infrastructure/ui/widgets.zig").dropdown;
const editors = @import("infrastructure/ui/widgets.zig").editor;

/// The dialog between frames; `category` is the one chosen, null for none.
pub const Form = struct {
    open: bool = false,
    /// The prefix changed; null for a new one.
    editing: ?Id = null,
    prefix: editors.Editor,
    description: editors.Editor,
    note: editors.Editor,
    category: ?Id = null,
    categories: dropdowns.Dropdown,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

    pub const init = prefix_form.init;
    pub const deinit = prefix_form.deinit;
    pub const create = prefix_form.create;
    pub const change = prefix_form.change;
    pub const build = prefix_form.build;
};

/// A field of the form: its key, the label over it and what it says while blank.
pub const What = struct { key: []const u8, label: []const u8, hint: []const u8 };
