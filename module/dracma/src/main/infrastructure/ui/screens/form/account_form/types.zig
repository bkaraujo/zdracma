//! The types of `screens/form/account_form`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const kind = @import("domain/ledger.zig").kind;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const account_form = @import("infrastructure/ui/screens/form/account_form/account_form.zig");
const waits = @import("infrastructure/ui/screens/wait.zig");
const dropdowns = @import("infrastructure/ui/widgets.zig").dropdown;
const editors = @import("infrastructure/ui/widgets.zig").editor;

/// The types in the order the list offers them.
pub const types = [_]kind.Type{ .bank, .cash, .credit, .broker, .asset, .liability, .equity, .income, .expense };

/// The dialog between frames; `parent` is the group chosen, null while it is still to choose.
pub const Form = struct {
    open: bool = false,
    /// The account changed; null for a new one.
    editing: ?Id = null,
    name: editors.Editor,
    type: kind.Type = .expense,
    parent: ?Id = null,
    kinds: dropdowns.Dropdown,
    parents: dropdowns.Dropdown,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

    /// What the two lists offer: the types, and the groups that take the type with their accounts.
    pub const Offers = struct { types: []const dropdowns.Option, groups: []const dropdowns.Option, accounts: []const Id };

    pub const init = account_form.init;
    pub const deinit = account_form.deinit;
    pub const create = account_form.create;
    pub const change = account_form.change;
    pub const build = account_form.build;
    pub const takes = account_form.takes;
};

/// The part of a dropdown and its label.
pub const Choice = struct { key: []const u8, label: []const u8 };
