//! The types of `screens/dialog/project_form`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const pickers = @import("infrastructure/ui/screens/account_list.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const group_form = @import("infrastructure/ui/screens/dialog/project_form/group_form.zig");
const item_form = @import("infrastructure/ui/screens/dialog/project_form/item_form.zig");
const project_form = @import("infrastructure/ui/screens/dialog/project_form/project_form.zig");
const waits = @import("infrastructure/ui/screens/wait.zig");
const editors = @import("infrastructure/ui/widgets.zig").editor;

/// The dialog of a project, new or changed; `group` null is a project in no group.
pub const ProjectForm = struct {
    /// The project on its way to be kept.
    asked: Id = @splat(0),
    open: bool = false,
    /// The project changed; null for a new one.
    editing: ?Id = null,
    name: editors.Editor,
    group: ?Id = null,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

    pub const init = project_form.init;
    pub const deinit = project_form.deinit;
    pub const create = project_form.create;
    pub const change = project_form.change;
    pub const build = project_form.build;
};

/// The dialog of a new group: an existing one is not changed here.
pub const GroupForm = struct {
    open: bool = false,
    name: editors.Editor,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

    pub const init = group_form.init;
    pub const deinit = group_form.deinit;
    pub const create = group_form.create;
    pub const build = group_form.build;
};

/// The dialog of an item of `project`, new or changed: `account` is its category, `cents` the value expected.
pub const ItemForm = struct {
    open: bool = false,
    /// The item changed; null for a new one.
    editing: ?Id = null,
    project: Id = @splat(0),
    description: editors.Editor,
    account: ?Id = null,
    cents: i64 = 0,
    list: pickers.List,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

    pub const init = item_form.init;
    pub const deinit = item_form.deinit;
    pub const create = item_form.create;
    pub const change = item_form.change;
    pub const build = item_form.build;
};
